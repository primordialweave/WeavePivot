import AppKit
import Foundation
import SwiftUI
import XCTest
@testable import WeaveDesignSystem
@testable import WeaveKernelCore
@testable import WeaveMenuBarPlugin
@testable import WeavePluginKit

private actor InMemoryPluginDataDirectoryBroker: PluginDataDirectoryBroker {
    private var files: [String: Data] = [:]

    func readFile(relativePath: String) async throws -> Data {
        guard let data = files[relativePath] else {
            throw CocoaError(.fileReadNoSuchFile)
        }
        return data
    }

    func writeFile(_ data: Data, relativePath: String) async throws {
        files[relativePath] = data
    }

    func deleteFile(relativePath: String) async throws {
        files.removeValue(forKey: relativePath)
    }

    func listFiles() async throws -> [String] {
        Array(files.keys).sorted()
    }

    func removeAllData() async throws {
        files.removeAll()
    }
}

@MainActor
private final class RecordingMenuBarHostBox {
    var messages: [(String, Bool)] = []
    var openedAccessibilityCount = 0
    var refreshCount = 0
    var mistEnabled = false
}

final class MenuBarPluginTests: XCTestCase {
    private func makePluginContext(services: PluginContextServices? = nil) -> PluginContext {
        PluginContext(
            pluginID: WeaveMenuBarPlugin.pluginID,
            grantedCapabilities: [],
            kernelVersion: SemanticVersion(major: 1, minor: 0, patch: 0),
            services: services
        )
    }

    // MARK: - 1. Install Location Eligibility (`ADR-033`)

    func testInstallLocationEligibilityClassifier() {
        XCTAssertEqual(
            MenuBarInstallLocation.evaluate(
                bundlePath: "/Applications/WeavePivot.app",
                launchServicesResolvedPath: "/Applications/WeavePivot.app"
            ),
            .eligible
        )
        XCTAssertEqual(
            MenuBarInstallLocation.evaluate(
                bundlePath: "/Applications/Utilities/WeavePivot.app",
                launchServicesResolvedPath: "/Applications/Utilities/WeavePivot.app"
            ),
            .eligible
        )
        XCTAssertEqual(
            MenuBarInstallLocation.evaluate(
                bundlePath: "/Users/example/Applications/WeavePivot.app",
                launchServicesResolvedPath: "/Users/example/Applications/WeavePivot.app"
            ),
            .outsideApplications
        )
        XCTAssertEqual(
            MenuBarInstallLocation.evaluate(
                bundlePath: "/private/var/folders/xx/yy/T/AppTranslocation/ABC123/d/WeavePivot.app",
                launchServicesResolvedPath: "/Applications/WeavePivot.app"
            ),
            .appTranslocated
        )
        XCTAssertEqual(
            MenuBarInstallLocation.evaluate(
                bundlePath: "/Applications/WeavePivot.app",
                launchServicesResolvedPath: "/tmp/DerivedData/WeavePivot.app"
            ),
            .launchServicesMismatch
        )
    }

    // MARK: - 2. Allowlist Calculation & Monotonic Union

    func testAllowlistCalculationAndMonotonicUnion() {
        XCTAssertTrue(MenuBarAllowlist.isAppleProcess("com.apple.controlcenter"))
        XCTAssertFalse(MenuBarAllowlist.isAppleProcess("com.raycast.macos"))
        XCTAssertEqual(MenuBarAllowlist.systemItemsAllowAll.count, 256)
        XCTAssertEqual(MenuBarAllowlist.systemItemsAllowAll.first?.intValue, 0)
        XCTAssertEqual(MenuBarAllowlist.systemItemsAllowAll.last?.intValue, 255)

        let own = "com.primordialweave.WeavePivot"
        let running: Set<String> = [own, "com.raycast.macos", "com.docker.docker", "com.apple.Finder"]

        XCTAssertFalse(
            MenuBarAllowlist.needsRestriction(
                runningBundleIDs: running,
                hiddenBundleIDs: ["com.notrunning.app"],
                temporarilyRevealedBundleIDs: [],
                ownBundleID: own
            )
        )
        XCTAssertTrue(
            MenuBarAllowlist.needsRestriction(
                runningBundleIDs: running,
                hiddenBundleIDs: ["com.raycast.macos"],
                temporarilyRevealedBundleIDs: [],
                ownBundleID: own
            )
        )
        XCTAssertFalse(
            MenuBarAllowlist.needsRestriction(
                runningBundleIDs: running,
                hiddenBundleIDs: ["com.raycast.macos"],
                temporarilyRevealedBundleIDs: ["com.raycast.macos"],
                ownBundleID: own
            )
        )

        // Even if ownBundleID is accidentally placed in hiddenBundleIDs, it is ALWAYS allowed.
        let allowed = MenuBarAllowlist.allowedBundleIdentifiers(
            runningBundleIDs: running,
            knownBundleIDs: ["com.historical.app", "com.raycast.macos"],
            hiddenBundleIDs: ["com.raycast.macos", own],
            temporarilyRevealedBundleIDs: [],
            ownBundleID: own
        )
        XCTAssertTrue(allowed.contains(own))
        XCTAssertTrue(allowed.contains("com.docker.docker"))
        XCTAssertTrue(allowed.contains("com.historical.app"))
        XCTAssertFalse(allowed.contains("com.raycast.macos"))

        // Auto-hide new apps ignores Apple apps, ownBundleID, and known apps.
        XCTAssertTrue(
            MenuBarAllowlist.shouldAutoHide(
                bundleID: "com.new.tool",
                autoHideNewApps: true,
                knownBundleIDs: ["com.known.tool"],
                ownBundleID: own
            )
        )
        XCTAssertFalse(
            MenuBarAllowlist.shouldAutoHide(
                bundleID: "com.known.tool",
                autoHideNewApps: true,
                knownBundleIDs: ["com.known.tool"],
                ownBundleID: own
            )
        )
        XCTAssertFalse(
            MenuBarAllowlist.shouldAutoHide(
                bundleID: "com.apple.SystemUIServer",
                autoHideNewApps: true,
                knownBundleIDs: [],
                ownBundleID: own
            )
        )
        XCTAssertFalse(
            MenuBarAllowlist.shouldAutoHide(
                bundleID: own,
                autoHideNewApps: true,
                knownBundleIDs: [],
                ownBundleID: own
            )
        )
    }

    // MARK: - 3. Dual-Engine Resolution Matrix

    func testDualEngineResolutionMatrix() {
        XCTAssertEqual(
            MenuBarAllowlist.resolveEngine(
                macOSMajorVersion: 27,
                systemBarHidingEnabled: false,
                preference: .automatic,
                installEligibility: .eligible,
                assessmentAvailable: true,
                hasActiveHiddenRunningApps: true,
                isTemporarilyRevealed: false,
                isAssessmentSuspended: false
            ),
            .publicDrawerOnly
        )

        XCTAssertEqual(
            MenuBarAllowlist.resolveEngine(
                macOSMajorVersion: 27,
                systemBarHidingEnabled: true,
                preference: .automatic,
                installEligibility: .eligible,
                assessmentAvailable: true,
                hasActiveHiddenRunningApps: true,
                isTemporarilyRevealed: true,
                isAssessmentSuspended: false
            ),
            .publicDrawerOnly
        )

        XCTAssertEqual(
            MenuBarAllowlist.resolveEngine(
                macOSMajorVersion: 27,
                systemBarHidingEnabled: true,
                preference: .automatic,
                installEligibility: .eligible,
                assessmentAvailable: true,
                hasActiveHiddenRunningApps: true,
                isTemporarilyRevealed: false,
                isAssessmentSuspended: false
            ),
            .assessmentMode
        )

        XCTAssertEqual(
            MenuBarAllowlist.resolveEngine(
                macOSMajorVersion: 27,
                systemBarHidingEnabled: true,
                preference: .automatic,
                installEligibility: .eligible,
                assessmentAvailable: true,
                hasActiveHiddenRunningApps: true,
                isTemporarilyRevealed: false,
                isAssessmentSuspended: true
            ),
            .assessmentSuspended
        )

        // On macOS 27 when ineligible (not in /Applications), automatic fails open to drawer-only;
        // explicit publicSpacerOnly engages calibrated spacer.
        XCTAssertEqual(
            MenuBarAllowlist.resolveEngine(
                macOSMajorVersion: 27,
                systemBarHidingEnabled: true,
                preference: .automatic,
                installEligibility: .outsideApplications,
                assessmentAvailable: true,
                hasActiveHiddenRunningApps: true,
                isTemporarilyRevealed: false,
                isAssessmentSuspended: false
            ),
            .publicDrawerOnly
        )

        XCTAssertEqual(
            MenuBarAllowlist.resolveEngine(
                macOSMajorVersion: 26,
                systemBarHidingEnabled: true,
                preference: .automatic,
                installEligibility: .eligible,
                assessmentAvailable: false,
                hasActiveHiddenRunningApps: true,
                isTemporarilyRevealed: false,
                isAssessmentSuspended: false
            ),
            .publicSpacer
        )

        XCTAssertEqual(
            MenuBarAllowlist.resolveEngine(
                macOSMajorVersion: 27,
                systemBarHidingEnabled: true,
                preference: .publicSpacerOnly,
                installEligibility: .eligible,
                assessmentAvailable: true,
                hasActiveHiddenRunningApps: true,
                isTemporarilyRevealed: false,
                isAssessmentSuspended: false
            ),
            .publicSpacer
        )
    }

    // MARK: - 4. Plugin Lifecycle, Drawer Rendering, Search, Trigger & Mist Redaction

    @MainActor
    func testMenuBarPluginLifecycleDrawerAndMistRedaction() async throws {
        let box = RecordingMenuBarHostBox()
        let scanner = MockMenuBarScanner(trusted: true)
        let assessment = MockMenuBarAssessmentController(loaded: true, compatible: true, detail: "mock-ready")
        let spacer = MockMenuBarSpacerController()

        let plugin = WeaveMenuBarPlugin(
            hostActions: MenuBarPluginHostActions(
                isMistEnabled: { box.mistEnabled },
                localize: { key, _ in key },
                openAccessibilitySettings: { box.openedAccessibilityCount += 1 },
                showToast: { msg, warn in box.messages.append((msg, warn)) },
                refreshIslandWidgets: { box.refreshCount += 1 }
            ),
            scanner: scanner,
            assessmentController: assessment,
            spacerController: spacer,
            eligibilityProvider: { .eligible },
            macOSMajorVersionProvider: { 27 },
            ownBundleID: "com.primordialweave.WeavePivot",
            observeWorkspaceNotifications: false
        )

        XCTAssertEqual(plugin.manifest.id, BuiltInPluginID.menuBar)
        XCTAssertEqual(plugin.manifest.iconName, "menuBarStars")
        XCTAssertTrue(plugin.manifest.canDisable)
        XCTAssertTrue(plugin.manifest.requiredCapabilities.isEmpty)
        XCTAssertFalse(plugin.manifest.declaresNetworkCapability)
        XCTAssertEqual(plugin.islandWidgets.first?.placement, .dedicatedCompartment)
        XCTAssertEqual(plugin.islandWidgets.first?.placement.allowsHubGrid, false)
        XCTAssertEqual(plugin.islandWidgets.first?.placement.allowsDedicatedCompartment, true)

        try await plugin.activate(context: makePluginContext())
        // Default OFF: neither assessment nor spacer activates on launch.
        XCTAssertFalse(assessment.isActive)
        XCTAssertFalse(spacer.isCollapsed)

        let compartmentSnap = await plugin.renderIslandWidget(
            widgetID: WeaveMenuBarPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true,
            fieldValues: [:]
        )
        XCTAssertEqual(compartmentSnap.iconName, "menuBarStars")
        let activeDeck = try unwrapMenuBarDeck(from: compartmentSnap)
        XCTAssertEqual(activeDeck.status, .active)
        XCTAssertTrue(activeDeck.items.contains(where: { $0.bundleID == "com.raycast.macos" }))
        // Apple system processes (`com.apple.*`) must never appear in the user deck.
        XCTAssertFalse(activeDeck.items.contains(where: { $0.bundleID == "com.apple.controlcenter" }))

        // Search filter narrows rendered items cleanly.
        let filteredSnap = await plugin.renderIslandWidget(
            widgetID: WeaveMenuBarPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true,
            fieldValues: ["search": .string("Docker")]
        )
        let filteredDeck = try unwrapMenuBarDeck(from: filteredSnap)
        XCTAssertTrue(filteredDeck.items.contains(where: { $0.bundleID == "com.docker.docker" }))
        XCTAssertFalse(filteredDeck.items.contains(where: { $0.bundleID == "com.raycast.macos" }))

        // Trigger AXPress through existential IslandWidgetContributing protocol dispatch (exact PluginRegistry path).
        let contributor: any IslandWidgetContributing = plugin
        _ = await contributor.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: WeaveMenuBarPlugin.pluginID,
                surfaceID: WeaveMenuBarPlugin.widgetID,
                actionID: WeaveMenuBarPlugin.ActionID.pressPrefix + "com.raycast.macos#0"
            ),
            widgetID: WeaveMenuBarPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        XCTAssertEqual(scanner.triggeredItemIDs(), ["com.raycast.macos#0"])
        XCTAssertEqual(box.messages.last?.0, "plugin.menubar.toast.triggered")
        XCTAssertEqual(box.messages.last?.1, false)

        // Mist Shield redacts all third-party app rows.
        box.mistEnabled = true
        let mistSnap = await plugin.renderIslandWidget(
            widgetID: WeaveMenuBarPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true,
            fieldValues: [:]
        )
        let mistDeck = try unwrapMenuBarDeck(from: mistSnap)
        XCTAssertEqual(mistDeck.status, .mistRedacted)
        XCTAssertTrue(mistDeck.items.isEmpty)
        box.mistEnabled = false

        // Untrusted Accessibility state renders permission gate and opens settings on click.
        scanner.setTrusted(false)
        let permSnap = await plugin.renderIslandWidget(
            widgetID: WeaveMenuBarPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true,
            fieldValues: [:]
        )
        let permDeck = try unwrapMenuBarDeck(from: permSnap)
        XCTAssertEqual(permDeck.status, .needsAccessibility)
        XCTAssertTrue(permDeck.items.isEmpty)
        _ = await contributor.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: WeaveMenuBarPlugin.pluginID,
                surfaceID: WeaveMenuBarPlugin.widgetID,
                actionID: WeaveMenuBarPlugin.ActionID.requestAccessibility
            ),
            widgetID: WeaveMenuBarPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        XCTAssertEqual(box.openedAccessibilityCount, 1)

        await plugin.deactivate()
    }

    // MARK: - 5. Dual-Engine Activation, Reveal, Suspension & Fail-Open Deactivation

    @MainActor
    func testDualEngineHidingRevealSuspensionAndFailOpen() async throws {
        let scanner = MockMenuBarScanner(trusted: true)
        let assessment = MockMenuBarAssessmentController(loaded: true, compatible: true, detail: "mock-ready")
        let spacer = MockMenuBarSpacerController()

        let plugin = WeaveMenuBarPlugin(
            scanner: scanner,
            assessmentController: assessment,
            spacerController: spacer,
            eligibilityProvider: { .eligible },
            macOSMajorVersionProvider: { 27 },
            ownBundleID: "com.primordialweave.WeavePivot",
            observeWorkspaceNotifications: false,
            triggerSettleDelayNanoseconds: 0,
            triggerRehideDelayNanoseconds: 60_000_000
        )

        try await plugin.activate(context: makePluginContext())
        await plugin.toggleHideApp(bundleID: "com.raycast.macos")
        await plugin.toggleHideApp(bundleID: "com.docker.docker")
        await plugin.setSystemBarHidingEnabled(true)

        XCTAssertTrue(assessment.isActive)
        XCTAssertFalse(spacer.isCollapsed)
        let lastAllowlist = try XCTUnwrap(assessment.appliedAllowlists.last)
        XCTAssertFalse(lastAllowlist.contains("com.raycast.macos"))
        XCTAssertFalse(lastAllowlist.contains("com.docker.docker"))
        XCTAssertTrue(lastAllowlist.contains("com.primordialweave.WeavePivot"))

        // Triggering a hidden item temporarily allows ONLY that single app (keeping other hidden apps hidden)
        // without suspending Assessment Mode, and automatically re-hides it after the interaction window.
        let pressed = await plugin.triggerItem(id: "com.raycast.macos#0")
        XCTAssertTrue(pressed)
        XCTAssertEqual(assessment.suspendCallCount, 0)
        XCTAssertTrue(assessment.isActive)
        let duringTriggerAllowlist = try XCTUnwrap(assessment.appliedAllowlists.last)
        XCTAssertTrue(duringTriggerAllowlist.contains("com.raycast.macos"))
        XCTAssertFalse(duringTriggerAllowlist.contains("com.docker.docker"))

        // After the re-hide delay, the clicked app is automatically tucked back in.
        try await Task.sleep(for: .milliseconds(140))
        XCTAssertTrue(assessment.isActive)
        let rehiddenAllowlist = try XCTUnwrap(assessment.appliedAllowlists.last)
        XCTAssertFalse(rehiddenAllowlist.contains("com.raycast.macos"))
        XCTAssertFalse(rehiddenAllowlist.contains("com.docker.docker"))

        // Temporary reveal clears Assessment Mode cleanly; toggling again re-activates it.
        await plugin.toggleTemporaryReveal()
        XCTAssertFalse(assessment.isActive)
        await plugin.toggleTemporaryReveal()
        XCTAssertTrue(assessment.isActive)

        // Deactivate MUST fail-open unconditionally.
        await plugin.deactivate()
        XCTAssertFalse(assessment.isActive)
        XCTAssertFalse(spacer.isCollapsed)
        XCTAssertGreaterThanOrEqual(assessment.clearCallCount, 1)
        XCTAssertGreaterThanOrEqual(spacer.clearCallCount, 1)

        // Fallback spacer on macOS 26 activates spacer with majorVersion == 26.
        let spacer26 = MockMenuBarSpacerController()
        let plugin26 = WeaveMenuBarPlugin(
            scanner: MockMenuBarScanner(trusted: true),
            assessmentController: MockMenuBarAssessmentController(loaded: false, compatible: false, detail: "macOS26"),
            spacerController: spacer26,
            eligibilityProvider: { .eligible },
            macOSMajorVersionProvider: { 26 },
            observeWorkspaceNotifications: false
        )
        try await plugin26.activate(context: makePluginContext())
        await plugin26.toggleHideApp(bundleID: "com.raycast.macos")
        await plugin26.setSystemBarHidingEnabled(true)
        XCTAssertTrue(spacer26.isCollapsed)
        XCTAssertEqual(spacer26.lastMajorVersion, 26)
        await plugin26.deactivate()

        // Explicit spacer mode on macOS 27 uses majorVersion == 27 (320 pt safe cap).
        let spacer27 = MockMenuBarSpacerController()
        let plugin27 = WeaveMenuBarPlugin(
            scanner: MockMenuBarScanner(trusted: true),
            assessmentController: MockMenuBarAssessmentController(loaded: true, compatible: true, detail: "ready"),
            spacerController: spacer27,
            eligibilityProvider: { .outsideApplications },
            macOSMajorVersionProvider: { 27 },
            observeWorkspaceNotifications: false
        )
        try await plugin27.activate(context: makePluginContext())
        await plugin27.handleSettingChanged(
            key: WeaveMenuBarPlugin.SettingKey.enginePreference,
            value: .string(MenuBarEnginePreference.publicSpacerOnly.rawValue)
        )
        await plugin27.toggleHideApp(bundleID: "com.raycast.macos")
        await plugin27.setSystemBarHidingEnabled(true)
        XCTAssertTrue(spacer27.isCollapsed)
        XCTAssertEqual(spacer27.lastMajorVersion, 27)
        await plugin27.deactivate()
    }

    // MARK: - 6. Persistence Round-Trip, Auto-Hide New Apps & Clock Region Hit Test

    @MainActor
    func testPersistenceAutoHideAndClockRegionHitTest() async throws {
        let broker = InMemoryPluginDataDirectoryBroker()
        let context = makePluginContext(services: PluginContextServices(dataDirectory: broker))

        let plugin1 = WeaveMenuBarPlugin(
            scanner: MockMenuBarScanner(trusted: true),
            assessmentController: MockMenuBarAssessmentController(loaded: false, compatible: false, detail: "off"),
            spacerController: MockMenuBarSpacerController(),
            eligibilityProvider: { .outsideApplications },
            macOSMajorVersionProvider: { 27 },
            observeWorkspaceNotifications: false
        )
        try await plugin1.activate(context: context)
        await plugin1.handleSettingChanged(key: WeaveMenuBarPlugin.SettingKey.autoHideNewApps, value: .bool(true))
        await plugin1.handleApplicationLaunched(bundleID: "com.brandnew.helper", appName: "BrandNew")
        await plugin1.handleApplicationLaunched(bundleID: "com.apple.TextEdit", appName: "TextEdit")
        await plugin1.deactivate()

        // Reload in a fresh plugin instance pointing at the same data directory.
        let plugin2 = WeaveMenuBarPlugin(
            scanner: MockMenuBarScanner(trusted: true),
            assessmentController: MockMenuBarAssessmentController(loaded: false, compatible: false, detail: "off"),
            spacerController: MockMenuBarSpacerController(),
            eligibilityProvider: { .outsideApplications },
            macOSMajorVersionProvider: { 27 },
            observeWorkspaceNotifications: false
        )
        try await plugin2.activate(context: context)
        let metrics = await plugin2.diagnosticMetrics()
        XCTAssertEqual(metrics["hiddenCount"], "1")
        XCTAssertEqual(metrics["accessibilityTrusted"], "true")
        XCTAssertEqual(metrics["installEligibility"], MenuBarInstallEligibility.outsideApplications.localizationKey)
        await plugin2.deactivate()

        // Exact Clock region hit test (1512×982 screen; Clock sits at x=1378..1486, with Control Center / Battery / Wi-Fi to its left and Siri to its right).
        let screenFrame = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let visibleFrame = CGRect(x: 0, y: 0, width: 1512, height: 949)
        let clockAppKitFrame = MenuBarClockClickBridge.appKitFrame(
            fromQuartzAXFrame: CGRect(x: 1378, y: 4, width: 108, height: 24),
            primaryScreenHeight: 982
        )
        XCTAssertEqual(clockAppKitFrame, CGRect(x: 1378, y: 954, width: 108, height: 24))
        // Inside exact Clock rect -> true.
        XCTAssertTrue(
            MenuBarClockClickBridge.isClockRegionClick(
                CGPoint(x: 1430, y: 966),
                clockFrames: [clockAppKitFrame],
                screenFrame: screenFrame,
                visibleFrame: visibleFrame
            )
        )
        // Control Center, Battery, Wi-Fi (left of Clock) and Siri (right of Clock) -> false.
        XCTAssertFalse(
            MenuBarClockClickBridge.isClockRegionClick(
                CGPoint(x: 1360, y: 966),
                clockFrames: [clockAppKitFrame],
                screenFrame: screenFrame,
                visibleFrame: visibleFrame
            )
        )
        XCTAssertFalse(
            MenuBarClockClickBridge.isClockRegionClick(
                CGPoint(x: 1305, y: 966),
                clockFrames: [clockAppKitFrame],
                screenFrame: screenFrame,
                visibleFrame: visibleFrame
            )
        )
        XCTAssertFalse(
            MenuBarClockClickBridge.isClockRegionClick(
                CGPoint(x: 1498, y: 966),
                clockFrames: [clockAppKitFrame],
                screenFrame: screenFrame,
                visibleFrame: visibleFrame
            )
        )
        // Rightmost Clock (no Siri to its right; right margin <= 16 pt) extends to the display edge.
        let rightmostClockAppKit = MenuBarClockClickBridge.appKitFrame(
            fromQuartzAXFrame: CGRect(x: 1396, y: 4, width: 108, height: 24),
            primaryScreenHeight: 982
        )
        XCTAssertTrue(
            MenuBarClockClickBridge.isClockRegionClick(
                CGPoint(x: 1510, y: 966),
                clockFrames: [rightmostClockAppKit],
                screenFrame: screenFrame,
                visibleFrame: visibleFrame
            )
        )
        // Missing AX clock frames -> NEVER fall back to a blind top-right strip.
        XCTAssertFalse(
            MenuBarClockClickBridge.isClockRegionClick(
                CGPoint(x: 1430, y: 966),
                clockFrames: [],
                screenFrame: screenFrame,
                visibleFrame: visibleFrame
            )
        )
        // Below menu bar -> false.
        XCTAssertFalse(
            MenuBarClockClickBridge.isClockRegionClick(
                CGPoint(x: 1430, y: 400),
                clockFrames: [clockAppKitFrame],
                screenFrame: screenFrame,
                visibleFrame: visibleFrame
            )
        )
    }

    @MainActor
    func testClockClickBridgeIgnoresSystemIconsAndOnlySuspendsOnBlockedClockClick() async throws {
        let screenFrame = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let visibleFrame = CGRect(x: 0, y: 0, width: 1512, height: 949)
        let clockQuartzFrame = CGRect(x: 1378, y: 4, width: 108, height: 24)

        final class CounterBox: @unchecked Sendable {
            private let lock = NSLock()
            private var _replayPoints: [CGPoint] = []
            private var _agentPingCount = 0
            private var _ncWindowsSequence: [Set<CGWindowID>] = []
            private var _currentNCWindows: Set<CGWindowID>?
            private var _nextOpenedWindowID: CGWindowID?

            func setNextOpenedWindowID(_ id: CGWindowID?) {
                lock.withLock { _nextOpenedWindowID = id }
            }

            func setNCWindowSequence(_ seq: [Set<CGWindowID>]) {
                lock.withLock {
                    _currentNCWindows = nil
                    _ncWindowsSequence = seq
                }
            }

            func setCurrentNCWindows(_ windows: Set<CGWindowID>) {
                lock.withLock {
                    _ncWindowsSequence = []
                    _currentNCWindows = windows
                }
            }

            func nextNCWindows() -> Set<CGWindowID> {
                lock.withLock {
                    if let current = _currentNCWindows {
                        return current
                    }
                    guard !_ncWindowsSequence.isEmpty else { return [] }
                    if _ncWindowsSequence.count == 1 { return _ncWindowsSequence[0] }
                    return _ncWindowsSequence.removeFirst()
                }
            }

            func recordAgentPing() -> Bool {
                lock.withLock { _agentPingCount += 1 }
                return true
            }

            func recordReplay(at point: CGPoint) -> Bool {
                lock.withLock {
                    _replayPoints.append(point)
                    if let openWindow = _nextOpenedWindowID {
                        _ncWindowsSequence = []
                        _currentNCWindows = [openWindow]
                    }
                }
                return true
            }

            var replayPoints: [CGPoint] {
                lock.withLock { _replayPoints }
            }

            var agentPingCount: Int {
                lock.withLock { _agentPingCount }
            }
        }

        @MainActor
        final class MockGhostCurtain: MenuBarGhostCurtainControlling {
            var shouldPresent = true
            private(set) var presentCount = 0
            private(set) var dismissCount = 0
            var onEvent: ((String) -> Void)?

            func present(
                clockAppKitFrame: CGRect,
                screenFrame: CGRect,
                visibleFrame: CGRect?,
                auxiliaryTopRightArea: CGRect?,
                displayID: CGDirectDisplayID,
                backingScaleFactor: CGFloat
            ) async -> Bool {
                presentCount += 1
                onEvent?("present:\(shouldPresent)")
                return shouldPresent
            }

            func dismiss() {
                dismissCount += 1
                onEvent?("dismiss")
            }
        }

        let counters = CounterBox()
        let curtain = MockGhostCurtain()
        var eventLog: [String] = []
        curtain.onEvent = { eventLog.append($0) }
        var suspendCount = 0
        var resumeCount = 0

        let bridge = MenuBarClockClickBridge(
            nativeClickSettleNanoseconds: 5_000_000,
            liftDelayNanoseconds: 5_000_000,
            restoreAfterPressNanoseconds: 25_000_000,
            panelPollNanoseconds: 5_000_000,
            curtainSettleNanoseconds: 5_000_000,
            curtainHoldAfterResumeNanoseconds: 35_000_000,
            ghostCurtain: curtain,
            clockFramesProvider: { [clockQuartzFrame] },
            waitForMenuBarAgentProvider: { counters.recordAgentPing() },
            replayClockClickAction: { point in
                counters.recordReplay(at: point)
            },
            notificationCenterWindowsProvider: { counters.nextNCWindows() },
            onSuspendRequested: {
                suspendCount += 1
                eventLog.append("suspend")
            },
            onResumeRequested: {
                resumeCount += 1
                eventLog.append("resume")
            }
        )

        // 1. Clicking Wi-Fi, Battery, Control Center, and Siri must NEVER suspend Assessment Mode or flash curtain.
        for systemIconX: CGFloat in [1278, 1304, 1335, 1365, 1498] {
            bridge.handleGlobalLeftClick(
                at: CGPoint(x: systemIconX, y: 966),
                screenFrame: screenFrame,
                visibleFrame: visibleFrame,
                primaryScreenHeight: 982
            )
            try await Task.sleep(for: .milliseconds(25))
        }
        XCTAssertEqual(suspendCount, 0, "Clicking Wi-Fi/Battery/Control Center/Siri must never lift Assessment Mode")
        XCTAssertEqual(curtain.presentCount, 0)
        XCTAssertTrue(counters.replayPoints.isEmpty)
        XCTAssertEqual(resumeCount, 0)

        // 2. Command-clicking the Clock (e.g. bar rearrangement) must not suspend either.
        bridge.handleGlobalLeftClick(
            at: CGPoint(x: 1430, y: 966),
            modifierFlags: [.command],
            screenFrame: screenFrame,
            visibleFrame: visibleFrame,
            primaryScreenHeight: 982
        )
        try await Task.sleep(for: .milliseconds(25))
        XCTAssertEqual(suspendCount, 0)
        XCTAssertEqual(curtain.presentCount, 0)

        // 3. Clicking the Clock while Notification Center is ALREADY open must NOT lift Assessment Mode
        //    or present the ghost curtain (macOS dismisses Notification Center natively).
        counters.setCurrentNCWindows([42])
        bridge.handleGlobalLeftClick(
            at: CGPoint(x: 1430, y: 966),
            screenFrame: screenFrame,
            visibleFrame: visibleFrame,
            primaryScreenHeight: 982
        )
        try await Task.sleep(for: .milliseconds(35))
        XCTAssertEqual(suspendCount, 0, "Closing an already-open Notification Center must never lift Assessment Mode")
        XCTAssertEqual(curtain.presentCount, 0)
        XCTAssertTrue(counters.replayPoints.isEmpty)
        XCTAssertEqual(resumeCount, 0)

        // 4. Clicking the Clock when macOS already opened Notification Center natively must NOT suspend.
        counters.setNCWindowSequence([[], [42]])
        bridge.handleGlobalLeftClick(
            at: CGPoint(x: 1430, y: 966),
            screenFrame: screenFrame,
            visibleFrame: visibleFrame,
            primaryScreenHeight: 982
        )
        try await Task.sleep(for: .milliseconds(40))
        XCTAssertEqual(suspendCount, 0, "Native Notification Center toggle must not suspend Assessment Mode")
        XCTAssertEqual(curtain.presentCount, 0)
        XCTAssertTrue(counters.replayPoints.isEmpty)

        // 5. Clicking the Clock when macOS blocked it presents the ghost curtain STRICTLY BEFORE lifting
        //    Assessment Mode, replays a real click onto the uncovered Clock, immediately restores Assessment
        //    Mode while Notification Center stays open, holds the curtain through MenuBarAgent's hidden
        //    reveal/re-hide animation, and then dismisses cleanly.
        eventLog.removeAll()
        counters.setCurrentNCWindows([])
        counters.setNextOpenedWindowID(77)
        bridge.handleGlobalLeftClick(
            at: CGPoint(x: 1430, y: 966),
            screenFrame: screenFrame,
            visibleFrame: visibleFrame,
            primaryScreenHeight: 982,
            auxiliaryTopRightArea: CGRect(x: 848.5, y: 949, width: 663.5, height: 33),
            displayID: 1,
            backingScaleFactor: 2.0
        )
        try await Task.sleep(for: .milliseconds(120))
        XCTAssertEqual(suspendCount, 1)
        XCTAssertEqual(counters.agentPingCount, 1)
        XCTAssertEqual(counters.replayPoints, [CGPoint(x: clockQuartzFrame.midX, y: clockQuartzFrame.midY)])
        XCTAssertEqual(resumeCount, 1, "Must immediately restore Assessment Mode even while Notification Center stays open")
        XCTAssertEqual(eventLog, ["present:true", "suspend", "resume", "dismiss"])

        // 6. Fallback when Screen Recording is not granted (`present` returns false): skips curtain hold
        //    and still lifts -> replays -> restores cleanly.
        eventLog.removeAll()
        curtain.shouldPresent = false
        counters.setNextOpenedWindowID(nil)
        counters.setCurrentNCWindows([])
        bridge.handleGlobalLeftClick(
            at: CGPoint(x: 1430, y: 966),
            screenFrame: screenFrame,
            visibleFrame: visibleFrame,
            primaryScreenHeight: 982,
            displayID: 1,
            backingScaleFactor: 2.0
        )
        try await Task.sleep(for: .milliseconds(90))
        XCTAssertEqual(suspendCount, 2)
        XCTAssertEqual(resumeCount, 2)
        XCTAssertEqual(eventLog, ["present:false", "suspend", "resume", "dismiss"])

        // 7. Banner-vs-panel predicate distinguishes open Notification Center from a screen-tall banner.
        XCTAssertFalse(MenuBarClockClickBridge.isNotificationCenterPanelOpen(windowIDs: [], axIdentifiers: ["widget-editor-button"]))
        XCTAssertFalse(MenuBarClockClickBridge.isNotificationCenterPanelOpen(windowIDs: [99], axIdentifiers: ["banner-title"]))
        XCTAssertTrue(MenuBarClockClickBridge.isNotificationCenterPanelOpen(windowIDs: [99], axIdentifiers: ["widget-editor-button"]))
        XCTAssertTrue(MenuBarClockClickBridge.isNotificationCenterPanelOpen(windowIDs: [99], axIdentifiers: nil))

        // 8. Ghost curtain geometry: notched display covers strictly notch-right ..< clockMinX - padding;
        //    non-notched display covers screenFrame.minX ..< clockMinX - padding; Clock itself is never covered.
        let clockAppKit = MenuBarClockClickBridge.appKitFrame(fromQuartzAXFrame: clockQuartzFrame, primaryScreenHeight: 982)
        let notchedCurtain = try XCTUnwrap(
            MenuBarGhostCurtainGeometry.resolve(
                clockAppKitFrame: clockAppKit,
                screenFrame: screenFrame,
                visibleFrame: visibleFrame,
                auxiliaryTopRightArea: CGRect(x: 848.5, y: 949, width: 663.5, height: 33),
                backingScaleFactor: 2.0
            )
        )
        XCTAssertEqual(notchedCurtain.appKitRect, CGRect(x: 848, y: 949, width: 526, height: 33))
        XCTAssertEqual(notchedCurtain.displayLocalSourceRect, CGRect(x: 848, y: 0, width: 526, height: 33))
        XCTAssertEqual(notchedCurtain.pixelWidth, 1052)
        XCTAssertEqual(notchedCurtain.pixelHeight, 66)
        XCTAssertLessThan(notchedCurtain.appKitRect.maxX, clockAppKit.minX)

        let externalFrame = CGRect(x: 1512, y: 0, width: 1920, height: 1080)
        let externalVisible = CGRect(x: 1512, y: 0, width: 1920, height: 1056)
        let externalClock = CGRect(x: 3300, y: 1056, width: 110, height: 24)
        let flatCurtain = try XCTUnwrap(
            MenuBarGhostCurtainGeometry.resolve(
                clockAppKitFrame: externalClock,
                screenFrame: externalFrame,
                visibleFrame: externalVisible,
                auxiliaryTopRightArea: nil,
                backingScaleFactor: 2.0
            )
        )
        XCTAssertEqual(flatCurtain.appKitRect, CGRect(x: 1512, y: 1056, width: 1784, height: 24))
        XCTAssertEqual(flatCurtain.displayLocalSourceRect, CGRect(x: 0, y: 0, width: 1784, height: 24))

        // 9. Secondary display stacked above primary converts Quartz top-left Y accurately.
        let secondaryClockAppKit = MenuBarClockClickBridge.appKitFrame(
            fromQuartzAXFrame: CGRect(x: 1700, y: -1076, width: 100, height: 24),
            primaryScreenHeight: 982
        )
        XCTAssertEqual(secondaryClockAppKit, CGRect(x: 1700, y: 2034, width: 100, height: 24))
    }

    // MARK: - 7. Composition Root Integration in Automated Mode

    @MainActor
    func testApplicationControllerWiresMenuBarPluginSafelyInAutomatedMode() async throws {
        let controller = ApplicationController(automated: true)
        controller.launch()
        defer { controller.cleanUp() }

        for _ in 0..<80 {
            await controller.refreshPluginRegistryState()
            if controller.pluginSnapshots.contains(where: { $0.id == BuiltInPluginID.menuBar }) {
                break
            }
            try await Task.sleep(for: .milliseconds(20))
        }

        let snapshot = try XCTUnwrap(controller.pluginSnapshots.first(where: { $0.id == BuiltInPluginID.menuBar }))
        XCTAssertEqual(snapshot.manifest.iconName, "menuBarStars")
        XCTAssertTrue(snapshot.supportsMenuBarPin)
        XCTAssertNotNil(snapshot.settingsDescriptor)
        XCTAssertFalse(controller.smokeMockMenuBarAssessment?.isActive ?? true)
        XCTAssertFalse(controller.smokeMockMenuBarSpacer?.isCollapsed ?? true)

        await controller.cleanUpAsync()
    }

    // MARK: - 8. Live Permission Recovery & Floating Permission Center

    @MainActor
    func testAccessibilityPermissionFlipAutoScansAndRefreshesIsland() async throws {
        let box = RecordingMenuBarHostBox()
        let scanner = MockMenuBarScanner(trusted: false)
        let plugin = WeaveMenuBarPlugin(
            hostActions: MenuBarPluginHostActions(
                isMistEnabled: { box.mistEnabled },
                localize: { key, _ in key },
                openAccessibilitySettings: { box.openedAccessibilityCount += 1 },
                showToast: { msg, warn in box.messages.append((msg, warn)) },
                refreshIslandWidgets: { box.refreshCount += 1 }
            ),
            scanner: scanner,
            assessmentController: MockMenuBarAssessmentController(loaded: false, compatible: false, detail: "off"),
            spacerController: MockMenuBarSpacerController(),
            eligibilityProvider: { .outsideApplications },
            macOSMajorVersionProvider: { 27 },
            observeWorkspaceNotifications: false
        )

        try await plugin.activate(context: makePluginContext())
        let initialMetrics = await plugin.diagnosticMetrics()
        XCTAssertEqual(initialMetrics["discoveredCount"], "0")

        let untrustedSnap = await plugin.renderIslandWidget(
            widgetID: WeaveMenuBarPlugin.widgetID,
            size: .canvas2x2,
            mode: .live,
            isCompartment: true,
            fieldValues: [:]
        )
        XCTAssertEqual(try unwrapMenuBarDeck(from: untrustedSnap).status, .needsAccessibility)

        // Grant Accessibility live and trigger refreshAfterPermissionChange().
        scanner.setTrusted(true)
        let trustedNow = await plugin.refreshAfterPermissionChange()
        XCTAssertTrue(trustedNow)
        let refreshedMetrics = await plugin.diagnosticMetrics()
        XCTAssertNotEqual(refreshedMetrics["discoveredCount"], "0")
        XCTAssertGreaterThanOrEqual(box.refreshCount, 1)

        let liveSnap = await plugin.renderIslandWidget(
            widgetID: WeaveMenuBarPlugin.widgetID,
            size: .canvas2x2,
            mode: .live,
            isCompartment: true,
            fieldValues: [:]
        )
        let liveDeck = try unwrapMenuBarDeck(from: liveSnap)
        XCTAssertEqual(liveDeck.status, .active)
        XCTAssertTrue(liveDeck.items.contains(where: { $0.bundleID == "com.raycast.macos" }))

        await plugin.deactivate()
    }

    @MainActor
    func testFirstTrustedRenderAfterUntrustedActivationAutoScansWithoutManualClick() async throws {
        let scanner = MockMenuBarScanner(trusted: false)
        let plugin = WeaveMenuBarPlugin(
            scanner: scanner,
            assessmentController: MockMenuBarAssessmentController(loaded: false, compatible: false, detail: "off"),
            spacerController: MockMenuBarSpacerController(),
            eligibilityProvider: { .outsideApplications },
            macOSMajorVersionProvider: { 27 },
            observeWorkspaceNotifications: false
        )

        try await plugin.activate(context: makePluginContext())
        let initialMetrics = await plugin.diagnosticMetrics()
        XCTAssertEqual(initialMetrics["discoveredCount"], "0")

        // Flip trust without calling refreshAfterPermissionChange() — opening the Island drawer must auto-scan.
        scanner.setTrusted(true)
        let snap = await plugin.renderIslandWidget(
            widgetID: WeaveMenuBarPlugin.widgetID,
            size: .canvas2x2,
            mode: .live,
            isCompartment: true,
            fieldValues: [:]
        )
        let postRenderMetrics = await plugin.diagnosticMetrics()
        XCTAssertNotEqual(postRenderMetrics["discoveredCount"], "0")
        XCTAssertTrue(try unwrapMenuBarDeck(from: snap).items.contains(where: { $0.bundleID == "com.raycast.macos" }))

        await plugin.deactivate()
    }

    @MainActor
    func testPermissionCenterSnapshotDiffOrderingAndAutomatedPresentation() async throws {
        let before = LivePermissionSnapshot(
            accessibility: false,
            screenRecording: false,
            pasteboard: .notDetermined,
            calendars: .notDetermined,
            automation: .notDetermined
        )
        let after = LivePermissionSnapshot(
            accessibility: true,
            screenRecording: true,
            pasteboard: .granted,
            calendars: .notDetermined,
            automation: .notDetermined
        )
        XCTAssertEqual(after.newlyGranted(comparedTo: before), [.accessibility, .screenRecording, .pasteboardRead])
        XCTAssertTrue(before.newlyGranted(comparedTo: after).isEmpty)

        // Drag-to-System-Settings vs prompt-on-demand classification & hero card visibility.
        XCTAssertTrue(LivePermissionSnapshot.supportsDragToSystemSettings(.accessibility))
        XCTAssertTrue(LivePermissionSnapshot.supportsDragToSystemSettings(.screenRecording))
        XCTAssertFalse(LivePermissionSnapshot.supportsDragToSystemSettings(.automation))
        XCTAssertFalse(LivePermissionSnapshot.supportsDragToSystemSettings(.folderBookmark))
        XCTAssertFalse(LivePermissionSnapshot.supportsDragToSystemSettings(.calendars))
        XCTAssertFalse(LivePermissionSnapshot.supportsDragToSystemSettings(.pasteboardRead))

        XCTAssertTrue(before.shouldShowDragHeroCard(focusedPermission: nil))
        XCTAssertTrue(before.shouldShowDragHeroCard(focusedPermission: .automation))
        XCTAssertFalse(after.shouldShowDragHeroCard(focusedPermission: nil))
        XCTAssertFalse(after.shouldShowDragHeroCard(focusedPermission: .automation))
        XCTAssertFalse(after.shouldShowDragHeroCard(focusedPermission: .folderBookmark))
        XCTAssertTrue(after.shouldShowDragHeroCard(focusedPermission: .accessibility))
        XCTAssertTrue(after.shouldShowDragHeroCard(focusedPermission: .screenRecording))

        let unordered: [OSPermissionAuditEntry] = [
            OSPermissionAuditEntry(permission: .automation, requesters: []),
            OSPermissionAuditEntry(permission: .pasteboardRead, requesters: []),
            OSPermissionAuditEntry(permission: .screenRecording, requesters: []),
            OSPermissionAuditEntry(permission: .accessibility, requesters: [])
        ]
        XCTAssertEqual(
            LivePermissionSnapshot.canonicalOrder(unordered).map(\.permission),
            [.accessibility, .screenRecording, .pasteboardRead, .automation]
        )

        let screenArea = CGRect(x: 0, y: 0, width: 1512, height: 940)
        let floatingFrame = PermissionCenterWindowController.resolveFloatingFrame(on: screenArea)
        XCTAssertGreaterThan(floatingFrame.midX, screenArea.midX)
        XCTAssertLessThanOrEqual(floatingFrame.maxX, screenArea.maxX)
        XCTAssertGreaterThanOrEqual(floatingFrame.minY, screenArea.minY)

        let controller = ApplicationController(automated: true)
        controller.launch()
        defer { controller.cleanUp() }

        controller.presentPermissionCenter(focusing: .accessibility, openSystemSettings: true)
        XCTAssertTrue(controller.permissionCenter.model.isPresented)
        XCTAssertEqual(controller.permissionCenter.model.focusedPermission, .accessibility)
        XCTAssertNil(controller.permissionCenter.panel)

        controller.permissionCenter.dismiss()
        XCTAssertFalse(controller.permissionCenter.model.isPresented)
        XCTAssertNil(controller.permissionCenter.model.focusedPermission)

        await controller.cleanUpAsync()
    }

    @MainActor
    func testPermissionCenterPanelNonActivatingAndDragSourceContracts() async throws {
        let panel = PermissionCenterPanel(contentRect: CGRect(x: 0, y: 0, width: 440, height: 520))
        defer { panel.orderOut(nil) }

        XCTAssertTrue(panel.styleMask.contains(.borderless))
        XCTAssertTrue(panel.styleMask.contains(.nonactivatingPanel))
        XCTAssertFalse(panel.styleMask.contains(.titled))
        XCTAssertFalse(panel.isOpaque)
        XCTAssertEqual(panel.backgroundColor, .clear)
        XCTAssertTrue(panel.hasShadow)
        XCTAssertTrue(panel.isFloatingPanel)
        XCTAssertEqual(panel.level, .floating)
        XCTAssertFalse(panel.hidesOnDeactivate)
        XCTAssertFalse(panel.canHide)
        XCTAssertTrue(panel.becomesKeyOnlyIfNeeded)
        XCTAssertFalse(panel.isMovableByWindowBackground)
        XCTAssertFalse(panel.canBecomeKey)
        XCTAssertFalse(panel.canBecomeMain)

        let hosting = PermissionCenterFirstMouseHostingView(rootView: EmptyView())
        XCTAssertTrue(hosting.acceptsFirstMouse(for: nil))
        XCTAssertFalse(hosting.mouseDownCanMoveWindow)

        let dragHandle = PermissionCenterDragHandleNSView()
        XCTAssertTrue(dragHandle.acceptsFirstMouse(for: nil))
        XCTAssertFalse(dragHandle.mouseDownCanMoveWindow)

        let panelSnapshot = ForegroundWindowSnapshot(
            isVisible: true,
            isMiniaturized: false,
            isNonActivatingPanel: panel.styleMask.contains(.nonactivatingPanel),
            canBecomeKey: panel.canBecomeKey,
            isExcludedFromWindowsMenu: panel.isExcludedFromWindowsMenu,
            isStatusBarWindow: false,
            isInteractiveOwnedWindow: false,
            isModalOrSheet: false
        )
        XCTAssertFalse(ForegroundActivationYieldPolicy.isForegroundInteractiveWindow(panelSnapshot))

        let bundleURL = URL(fileURLWithPath: "/Applications/WeavePivot.app")
        let dragView = DraggableAppBundleNSView(bundleURL: bundleURL)
        XCTAssertFalse(dragView.mouseDownCanMoveWindow)
        XCTAssertTrue(dragView.acceptsFirstMouse(for: nil))
        XCTAssertTrue(dragView.clipsToBounds)

        let externalMask = DraggableAppBundleNSView.dragOperationMask(for: .outsideApplication)
        XCTAssertTrue(externalMask.contains(.copy))
        XCTAssertTrue(externalMask.contains(.link))
        XCTAssertTrue(externalMask.contains(.generic))
        XCTAssertFalse(externalMask.contains(.move))
        XCTAssertFalse(externalMask.contains(.delete))

        let item = DraggableAppBundleNSView.makeDraggingItem(
            for: bundleURL,
            icon: NSImage(size: NSSize(width: 48, height: 48)),
            frame: NSRect(x: 0, y: 0, width: 56, height: 56)
        )
        XCTAssertEqual((item.item as? URL)?.path, bundleURL.path)

        let controller = ApplicationController(automated: true)
        controller.launch()
        defer { controller.cleanUp() }

        XCTAssertEqual(controller.islandHost.isWeftOutboundDragActive?(), false)
        controller.permissionCenter.model.isDraggingAppIcon = true
        XCTAssertEqual(controller.islandHost.isWeftOutboundDragActive?(), true)
        controller.permissionCenter.model.isDraggingAppIcon = false
        XCTAssertEqual(controller.islandHost.isWeftOutboundDragActive?(), false)

        // Verify the real rendered PermissionCenterView exposes both DraggableAppBundleNSView
        // and PermissionCenterDragHandleNSView directly to hitTest with zero SwiftUI occlusion.
        let fullHosting = PermissionCenterFirstMouseHostingView(
            rootView: PermissionCenterView(
                controller: controller,
                model: controller.permissionCenter.model,
                onGrant: { _ in },
                onClose: {}
            )
        )
        panel.contentView = fullHosting
        panel.setFrame(CGRect(x: 0, y: 0, width: 440, height: 520), display: true)
        fullHosting.layoutSubtreeIfNeeded()

        func findDescendant<T: NSView>(of type: T.Type, in root: NSView) -> T? {
            if let match = root as? T { return match }
            for sub in root.subviews {
                if let match = findDescendant(of: type, in: sub) {
                    return match
                }
            }
            return nil
        }

        let liveDragIcon = try XCTUnwrap(findDescendant(of: DraggableAppBundleNSView.self, in: fullHosting))
        let dragIconCenterInWindow = liveDragIcon.convert(
            NSPoint(x: liveDragIcon.bounds.midX, y: liveDragIcon.bounds.midY),
            to: nil
        )
        let dragIconPointInSuperview = fullHosting.superview?.convert(dragIconCenterInWindow, from: nil) ?? dragIconCenterInWindow
        let hitDragView = fullHosting.hitTest(dragIconPointInSuperview)
        XCTAssertTrue(
            hitDragView === liveDragIcon,
            "Expected hitTest at \(dragIconPointInSuperview) to reach DraggableAppBundleNSView, got \(String(describing: hitDragView))"
        )

        let liveHeaderHandle = try XCTUnwrap(findDescendant(of: PermissionCenterDragHandleNSView.self, in: fullHosting))
        let handleCenterInWindow = liveHeaderHandle.convert(
            NSPoint(x: liveHeaderHandle.bounds.midX, y: liveHeaderHandle.bounds.midY),
            to: nil
        )
        let handlePointInSuperview = fullHosting.superview?.convert(handleCenterInWindow, from: nil) ?? handleCenterInWindow
        let hitHandleView = fullHosting.hitTest(handlePointInSuperview)
        XCTAssertTrue(
            hitHandleView === liveHeaderHandle,
            "Expected hitTest at \(handlePointInSuperview) to reach PermissionCenterDragHandleNSView, got \(String(describing: hitHandleView))"
        )

        panel.contentView = nil
        await controller.cleanUpAsync()
    }

    @MainActor
    func testIslandWidgetActionProtocolDispatchTogglesHideAndPersists() async throws {
        let box = RecordingMenuBarHostBox()
        let broker = InMemoryPluginDataDirectoryBroker()
        let scanner = MockMenuBarScanner(trusted: true)
        let assessment = MockMenuBarAssessmentController(loaded: true, compatible: true, detail: "mock-ready")
        let spacer = MockMenuBarSpacerController()

        let plugin = WeaveMenuBarPlugin(
            hostActions: MenuBarPluginHostActions(
                isMistEnabled: { box.mistEnabled },
                localize: { key, _ in key },
                openAccessibilitySettings: { box.openedAccessibilityCount += 1 },
                showToast: { msg, warn in box.messages.append((msg, warn)) },
                refreshIslandWidgets: { box.refreshCount += 1 }
            ),
            scanner: scanner,
            assessmentController: assessment,
            spacerController: spacer,
            eligibilityProvider: { .eligible },
            macOSMajorVersionProvider: { 27 },
            ownBundleID: "com.primordialweave.WeavePivot",
            observeWorkspaceNotifications: false
        )

        try await plugin.activate(context: makePluginContext(services: PluginContextServices(dataDirectory: broker)))
        let contributor: any IslandWidgetContributing = plugin
        let initialRefreshCount = box.refreshCount

        // Clicking "敛入" via IslandWidgetContributing existential must auto-enable hiding, engage Assessment Mode,
        // persist hiddenBundleIDs, flip the row button to "恢复", and keep the active search filter intact.
        let hiddenSnapOptional = await contributor.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: WeaveMenuBarPlugin.pluginID,
                surfaceID: WeaveMenuBarPlugin.widgetID,
                actionID: WeaveMenuBarPlugin.ActionID.toggleHideAppPrefix + "com.raycast.macos",
                fieldValues: ["search": .string("Ray")]
            ),
            widgetID: WeaveMenuBarPlugin.widgetID,
            size: .wide2x1,
            isCompartment: true
        )
        let hiddenSnap = try XCTUnwrap(hiddenSnapOptional)
        let hiddenDeck = try unwrapMenuBarDeck(from: hiddenSnap)

        XCTAssertTrue(plugin.currentPersistedState().hiddenBundleIDs.contains("com.raycast.macos"))
        XCTAssertTrue(plugin.currentPersistedState().systemBarHidingEnabled)
        XCTAssertTrue(assessment.isActive)
        XCTAssertFalse(try XCTUnwrap(assessment.appliedAllowlists.last).contains("com.raycast.macos"))
        XCTAssertEqual(box.refreshCount, initialRefreshCount, "Action handler returns snapshot directly without clobbering search filter")
        XCTAssertTrue(hiddenDeck.items.contains(where: { $0.bundleID == "com.raycast.macos" && $0.isHidden }))
        XCTAssertFalse(hiddenDeck.items.contains(where: { $0.bundleID == "com.docker.docker" }))
        XCTAssertEqual(hiddenDeck.hiddenCount, 1)

        // Clicking again restores the app and clears Assessment Mode.
        let restoredSnapOptional = await contributor.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: WeaveMenuBarPlugin.pluginID,
                surfaceID: WeaveMenuBarPlugin.widgetID,
                actionID: WeaveMenuBarPlugin.ActionID.toggleHideAppPrefix + "com.raycast.macos"
            ),
            widgetID: WeaveMenuBarPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        let restoredSnap = try XCTUnwrap(restoredSnapOptional)
        let restoredDeck = try unwrapMenuBarDeck(from: restoredSnap)

        XCTAssertFalse(plugin.currentPersistedState().hiddenBundleIDs.contains("com.raycast.macos"))
        XCTAssertFalse(assessment.isActive)
        XCTAssertTrue(restoredDeck.items.contains(where: { $0.bundleID == "com.raycast.macos" && !$0.isHidden }))
        XCTAssertEqual(restoredDeck.hiddenCount, 0)

        await plugin.deactivate()
    }

    @MainActor
    func testAppleSystemProcessesAreFilteredAndPrunedFromPersistedState() async throws {
        let broker = InMemoryPluginDataDirectoryBroker()
        let polluted = MenuBarPersistedState(
            hiddenBundleIDs: ["com.apple.MenuBarAgent", "com.raycast.macos"],
            knownBundleIDs: ["com.apple.MenuBarAgent", "com.apple.TextInputMenuAgent", "com.apple.systempreferences", "com.raycast.macos"],
            knownAppNames: [
                "com.apple.MenuBarAgent": "MenuBarAgent",
                "com.apple.TextInputMenuAgent": "TextInputMenuAgent",
                "com.raycast.macos": "Raycast",
            ],
            systemBarHidingEnabled: true
        )
        try await broker.writeFile(JSONEncoder().encode(polluted), relativePath: "menubar-state-v1.json")

        let scanner = MockMenuBarScanner(
            trusted: true,
            items: [
                MenuBarItemEntry(id: "com.apple.MenuBarAgent#0", bundleID: "com.apple.MenuBarAgent", appName: "MenuBarAgent", itemTitle: "MenuBarAgent", pid: 668, isSystemApp: true),
                MenuBarItemEntry(id: "com.apple.TextInputMenuAgent#0", bundleID: "com.apple.TextInputMenuAgent", appName: "TextInputMenuAgent", itemTitle: "TextInputMenuAgent", pid: 670, isSystemApp: true),
                MenuBarItemEntry(id: "com.meta.endo#0", bundleID: "com.meta.endo", appName: "Muse", appBundlePath: "/Applications/Muse.app", itemTitle: "Muse", pid: 94603),
            ]
        )

        let plugin = WeaveMenuBarPlugin(
            scanner: scanner,
            assessmentController: MockMenuBarAssessmentController(loaded: true, compatible: true, detail: "ready"),
            spacerController: MockMenuBarSpacerController(),
            eligibilityProvider: { .eligible },
            macOSMajorVersionProvider: { 27 },
            observeWorkspaceNotifications: false
        )

        try await plugin.activate(context: makePluginContext(services: PluginContextServices(dataDirectory: broker)))
        let persisted = plugin.currentPersistedState()
        XCTAssertFalse(persisted.hiddenBundleIDs.contains("com.apple.MenuBarAgent"))
        XCTAssertFalse(persisted.knownBundleIDs.contains("com.apple.TextInputMenuAgent"))
        XCTAssertFalse(persisted.knownBundleIDs.contains("com.apple.systempreferences"))
        XCTAssertTrue(persisted.knownBundleIDs.contains("com.meta.endo"))

        await plugin.toggleHideApp(bundleID: "com.apple.MenuBarAgent")
        XCTAssertFalse(plugin.currentPersistedState().hiddenBundleIDs.contains("com.apple.MenuBarAgent"))

        let apps = plugin.managedApps()
        XCTAssertFalse(apps.contains(where: { $0.bundleID.hasPrefix("com.apple.") }))
        XCTAssertEqual(apps.first(where: { $0.bundleID == "com.meta.endo" })?.appBundlePath, "/Applications/Muse.app")

        await plugin.deactivate()
    }

    @MainActor
    func testAssessmentBridgeProbesRealMenuBarClientCoreABIOnMacOS27() {
        let controller = LiveMenuBarAssessmentController()
        let probe = controller.probeAvailability()
        if ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27 {
            XCTAssertTrue(probe.loaded, "MenuBarClientCore should load on macOS 27+: \(probe.detail)")
            XCTAssertTrue(probe.compatible, "MenuBarClientCore ABI must match verified selectors: \(probe.detail)")
        } else {
            // On macOS 26, bridge must fail-closed cleanly without crashing.
            XCTAssertFalse(probe.compatible)
        }
    }

    @MainActor
    func testMenuBarPinningConformanceIconAndActions() async throws {
        var openedCompartmentCount = 0
        let scanner = MockMenuBarScanner(trusted: true)
        let assessment = MockMenuBarAssessmentController(loaded: true, compatible: true, detail: "ready")
        let spacer = MockMenuBarSpacerController()

        let plugin = WeaveMenuBarPlugin(
            hostActions: MenuBarPluginHostActions(
                openCompartment: { openedCompartmentCount += 1 }
            ),
            scanner: scanner,
            assessmentController: assessment,
            spacerController: spacer,
            eligibilityProvider: { .eligible },
            macOSMajorVersionProvider: { 27 },
            observeWorkspaceNotifications: false
        )

        let contributor: any MenuBarContributing = plugin
        XCTAssertTrue(contributor.supportsMenuBarPin)
        XCTAssertEqual(
            contributor.pinnedMenuBarItems.map(\.id),
            [
                WeaveMenuBarPlugin.ActionID.openCompartment,
                WeaveMenuBarPlugin.ActionID.toggleReveal,
                WeaveMenuBarPlugin.ActionID.scan,
            ]
        )

        try await plugin.activate(context: makePluginContext())
        try await contributor.executeMenuBarItem(itemID: WeaveMenuBarPlugin.ActionID.openCompartment)
        XCTAssertEqual(openedCompartmentCount, 1)

        await plugin.toggleHideApp(bundleID: "com.raycast.macos")
        await plugin.setSystemBarHidingEnabled(true)
        XCTAssertTrue(assessment.isActive)

        try await contributor.executeMenuBarItem(itemID: WeaveMenuBarPlugin.ActionID.toggleReveal)
        XCTAssertFalse(assessment.isActive)

        let extraItem = MenuBarItemEntry(
            id: "com.meta.endo#0",
            bundleID: "com.meta.endo",
            appName: "Muse",
            itemTitle: "Muse",
            pid: 94603
        )
        scanner.setItems(MockMenuBarScanner.sampleItems() + [extraItem])
        try await contributor.executeMenuBarItem(itemID: WeaveMenuBarPlugin.ActionID.scan)
        XCTAssertTrue(plugin.currentDiscoveredItems().contains(where: { $0.bundleID == "com.meta.endo" }))

        let monoIcon = try XCTUnwrap(
            ShellMenuController.menuBarStarsIconImage(style: .monochromeTemplate, accessibilityDescription: "敛星")
        )
        XCTAssertTrue(monoIcon.isTemplate)
        XCTAssertEqual(monoIcon.size, NSSize(width: 18, height: 18))

        let celadonIcon = try XCTUnwrap(
            ShellMenuController.menuBarStarsIconImage(style: .celadonTinted, accessibilityDescription: "敛星")
        )
        XCTAssertFalse(celadonIcon.isTemplate)
        XCTAssertEqual(celadonIcon.size, NSSize(width: 18, height: 18))

        await plugin.deactivate()
    }

    // MARK: - 9. Phase 1 (`MB-P1-01` ~ `MB-P1-05`)

    /// TC-MB-101: Three-tier exclusivity, Temporary Reveal keeping `.alwaysHidden` tucked away,
    /// `autoHideNewApps` skipping `.pinnedVisible`, and backward-compatible legacy v1 JSON decoding.
    @MainActor
    func testPhase1ThreeTierExclusivityRevealAndLegacyDecode() async throws {
        // Legacy v1 JSON without Phase 1 fields must decode cleanly with sensible defaults.
        let legacyJSON = """
        {
          "version": 1,
          "hiddenBundleIDs": ["com.raycast.macos"],
          "knownBundleIDs": ["com.raycast.macos"],
          "knownAppNames": {"com.raycast.macos": "Raycast"},
          "pinnedBundleIDs": [],
          "systemBarHidingEnabled": true,
          "autoHideNewApps": false,
          "enginePreference": "automatic"
        }
        """.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(MenuBarPersistedState.self, from: legacyJSON)
        XCTAssertEqual(decoded.tier(for: "com.raycast.macos"), .collected)
        XCTAssertEqual(decoded.tier(for: "com.docker.docker"), .pinnedVisible)
        XCTAssertEqual(decoded.autoRehidePolicy, .after3Seconds)
        XCTAssertTrue(decoded.alwaysHiddenBundleIDs.isEmpty)
        XCTAssertTrue(decoded.pinnedOrder.isEmpty)

        let scanner = MockMenuBarScanner(trusted: true)
        let assessment = MockMenuBarAssessmentController(loaded: true, compatible: true, detail: "ready")
        let spacer = MockMenuBarSpacerController()

        let plugin = WeaveMenuBarPlugin(
            scanner: scanner,
            assessmentController: assessment,
            spacerController: spacer,
            eligibilityProvider: { .eligible },
            macOSMajorVersionProvider: { 27 },
            ownBundleID: "com.primordialweave.WeavePivot",
            observeWorkspaceNotifications: false
        )

        try await plugin.activate(context: makePluginContext())
        await plugin.setAppTier(.collected, for: "com.raycast.macos")
        await plugin.setAppTier(.alwaysHidden, for: "com.docker.docker")
        await plugin.setAppTier(.pinnedVisible, for: "com.agilebits.onepassword7")
        await plugin.setSystemBarHidingEnabled(true)

        let state = plugin.currentPersistedState()
        XCTAssertEqual(state.tier(for: "com.raycast.macos"), .collected)
        XCTAssertEqual(state.tier(for: "com.docker.docker"), .alwaysHidden)
        XCTAssertEqual(state.tier(for: "com.agilebits.onepassword7"), .pinnedVisible)
        XCTAssertFalse(state.hiddenBundleIDs.contains("com.docker.docker"))
        XCTAssertTrue(state.alwaysHiddenBundleIDs.contains("com.docker.docker"))

        // Initial Assessment Mode hides both `.collected` and `.alwaysHidden`, keeps `.pinnedVisible`.
        let initialAllowlist = try XCTUnwrap(assessment.appliedAllowlists.last)
        XCTAssertFalse(initialAllowlist.contains("com.raycast.macos"))
        XCTAssertFalse(initialAllowlist.contains("com.docker.docker"))
        XCTAssertTrue(initialAllowlist.contains("com.agilebits.onepassword7"))

        // Temporary Reveal releases `.collected` ONLY; `.alwaysHidden` stays hidden under Assessment Mode!
        await plugin.toggleTemporaryReveal()
        XCTAssertTrue(assessment.isActive, "Running .alwaysHidden app must keep Assessment Mode active during Temporary Reveal")
        let revealedAllowlist = try XCTUnwrap(assessment.appliedAllowlists.last)
        XCTAssertTrue(revealedAllowlist.contains("com.raycast.macos"))
        XCTAssertFalse(revealedAllowlist.contains("com.docker.docker"))

        // `autoHideNewApps` must respect explicit `.pinnedVisible` choice and not auto-hide it.
        await plugin.handleSettingChanged(key: WeaveMenuBarPlugin.SettingKey.autoHideNewApps, value: .bool(true))
        await plugin.setAppTier(.pinnedVisible, for: "com.brand.pinned")
        await plugin.handleApplicationLaunched(bundleID: "com.brand.pinned", appName: "PinnedApp")
        XCTAssertEqual(plugin.currentPersistedState().tier(for: "com.brand.pinned"), .pinnedVisible)

        await plugin.deactivate()
    }

    /// TC-MB-102: Offline Chinese Pinyin (initials + full) & English initials search,
    /// plus Quick Search shortcut descriptor (no `⇧⌘M` collision) and `openQuickSearch` focus bump.
    @MainActor
    func testPhase1OfflinePinyinSearchAndQuickSearchShortcut() async throws {
        XCTAssertTrue(MenuBarSearchMatcher.matches(query: "wyy", appName: "网易云音乐", bundleID: "com.netease.163music"))
        XCTAssertTrue(MenuBarSearchMatcher.matches(query: "wangyi", appName: "网易云音乐", bundleID: "com.netease.163music"))
        XCTAssertTrue(MenuBarSearchMatcher.matches(query: "dd", appName: "Docker Desktop", bundleID: "com.docker.docker"))
        XCTAssertTrue(MenuBarSearchMatcher.matches(query: "wp", appName: "WeavePivot", bundleID: "com.primordialweave.WeavePivot"))
        XCTAssertFalse(MenuBarSearchMatcher.matches(query: "qq", appName: "网易云音乐", bundleID: "com.netease.163music"))

        var openedQuickSearchCount = 0
        let scanner = MockMenuBarScanner(
            trusted: true,
            items: MockMenuBarScanner.sampleItems() + [
                MenuBarItemEntry(
                    id: "com.netease.163music#0",
                    bundleID: "com.netease.163music",
                    appName: "网易云音乐",
                    itemTitle: "网易云音乐",
                    pid: 5555
                )
            ]
        )
        let plugin = WeaveMenuBarPlugin(
            hostActions: MenuBarPluginHostActions(
                openQuickSearch: { openedQuickSearchCount += 1 }
            ),
            scanner: scanner,
            assessmentController: MockMenuBarAssessmentController(loaded: false, compatible: false, detail: "off"),
            spacerController: MockMenuBarSpacerController(),
            eligibilityProvider: { .outsideApplications },
            macOSMajorVersionProvider: { 27 },
            observeWorkspaceNotifications: false
        )

        // Shortcut descriptor must exist and default to `nil` (avoiding MistShield `⇧⌘M` conflict).
        let quickShortcut = try XCTUnwrap(plugin.shortcutDescriptors.first(where: { $0.id == WeaveMenuBarPlugin.ActionID.quickSearch }))
        XCTAssertNil(quickShortcut.defaultCombination)

        try await plugin.activate(context: makePluginContext())
        let filtered = plugin.managedApps(filterQuery: "wyy")
        XCTAssertEqual(filtered.map(\.bundleID), ["com.netease.163music"])

        // Executing Quick Search bumps `autoFocusSearchToken` and invokes `openQuickSearch`.
        try await plugin.executeQuickCommand(commandID: WeaveMenuBarPlugin.ActionID.quickSearch)
        XCTAssertEqual(openedQuickSearchCount, 1)

        let snap = await plugin.renderIslandWidget(
            widgetID: WeaveMenuBarPlugin.widgetID,
            size: .canvas2x2,
            mode: .live,
            isCompartment: true,
            fieldValues: [:]
        )
        let deck = try unwrapMenuBarDeck(from: snap)
        XCTAssertGreaterThan(deck.autoFocusSearchToken, 0)
        let neteaseItem = try XCTUnwrap(deck.items.first(where: { $0.bundleID == "com.netease.163music" }))
        XCTAssertTrue(neteaseItem.searchTokens.contains("wyy"))

        await plugin.deactivate()
    }

    /// TC-MB-103: Favorite star pinning, deterministic `pinnedOrder` Move Up / Move Down, and persistence across reload.
    @MainActor
    func testPhase1FavoritePinningAndOrderPersistence() async throws {
        let broker = InMemoryPluginDataDirectoryBroker()
        let context = makePluginContext(services: PluginContextServices(dataDirectory: broker))

        let plugin1 = WeaveMenuBarPlugin(
            scanner: MockMenuBarScanner(trusted: true),
            assessmentController: MockMenuBarAssessmentController(loaded: false, compatible: false, detail: "off"),
            spacerController: MockMenuBarSpacerController(),
            eligibilityProvider: { .outsideApplications },
            macOSMajorVersionProvider: { 27 },
            observeWorkspaceNotifications: false
        )

        try await plugin1.activate(context: context)
        await plugin1.toggleFavoritePin(bundleID: "com.docker.docker")
        await plugin1.toggleFavoritePin(bundleID: "com.raycast.macos")
        XCTAssertEqual(plugin1.currentPersistedState().pinnedOrder, ["com.docker.docker", "com.raycast.macos"])

        // Move Raycast up ahead of Docker Desktop.
        let moved = await plugin1.moveFavoritePin(bundleID: "com.raycast.macos", delta: -1)
        XCTAssertTrue(moved)
        XCTAssertEqual(plugin1.currentPersistedState().pinnedOrder, ["com.raycast.macos", "com.docker.docker"])

        let orderedApps = plugin1.managedApps()
        XCTAssertEqual(Array(orderedApps.prefix(2).map(\.bundleID)), ["com.raycast.macos", "com.docker.docker"])
        XCTAssertTrue(orderedApps[0].isFavoritePinned)
        XCTAssertTrue(orderedApps[1].isFavoritePinned)
        await plugin1.deactivate()

        // Reload from disk and verify starred ordering survives restart.
        let plugin2 = WeaveMenuBarPlugin(
            scanner: MockMenuBarScanner(trusted: true),
            assessmentController: MockMenuBarAssessmentController(loaded: false, compatible: false, detail: "off"),
            spacerController: MockMenuBarSpacerController(),
            eligibilityProvider: { .outsideApplications },
            macOSMajorVersionProvider: { 27 },
            observeWorkspaceNotifications: false
        )
        try await plugin2.activate(context: context)
        XCTAssertEqual(plugin2.currentPersistedState().pinnedOrder, ["com.raycast.macos", "com.docker.docker"])
        let reloadedApps = plugin2.managedApps()
        XCTAssertEqual(Array(reloadedApps.prefix(2).map(\.bundleID)), ["com.raycast.macos", "com.docker.docker"])

        // Unpinning removes from `pinnedOrder`.
        await plugin2.toggleFavoritePin(bundleID: "com.raycast.macos")
        XCTAssertEqual(plugin2.currentPersistedState().pinnedOrder, ["com.docker.docker"])
        await plugin2.deactivate()
    }

    /// TC-MB-104: Multi-status-item app (`×N`) preserves all sub-items (even when hidden)
    /// and triggers exact `itemIndex` without cross-firing index 0.
    @MainActor
    func testPhase1MultiStatusItemSubItemsPreservedAndTriggeredPrecisely() async throws {
        let multiItems = [
            MenuBarItemEntry(id: "com.bjango.istatmenus#0", bundleID: "com.bjango.istatmenus", appName: "iStat Menus", itemTitle: "CPU", pid: 4001, itemIndex: 0),
            MenuBarItemEntry(id: "com.bjango.istatmenus#1", bundleID: "com.bjango.istatmenus", appName: "iStat Menus", itemTitle: "Network", pid: 4001, itemIndex: 1),
            MenuBarItemEntry(id: "com.bjango.istatmenus#2", bundleID: "com.bjango.istatmenus", appName: "iStat Menus", itemTitle: "Sensors", pid: 4001, itemIndex: 2),
        ]
        let scanner = MockMenuBarScanner(trusted: true, items: multiItems)
        let assessment = MockMenuBarAssessmentController(loaded: true, compatible: true, detail: "ready")

        let plugin = WeaveMenuBarPlugin(
            scanner: scanner,
            assessmentController: assessment,
            spacerController: MockMenuBarSpacerController(),
            eligibilityProvider: { .eligible },
            macOSMajorVersionProvider: { 27 },
            observeWorkspaceNotifications: false,
            triggerSettleDelayNanoseconds: 0
        )

        try await plugin.activate(context: makePluginContext())
        await plugin.setAppTier(.collected, for: "com.bjango.istatmenus")
        await plugin.setSystemBarHidingEnabled(true)

        // Simulate app hidden from live AX scan while its process stays running:
        // cached subItems must stay intact for `×3` expansion.
        scanner.setItems([], runningBundleIDs: ["com.bjango.istatmenus"])
        await plugin.performScan(refreshHost: false)
        let appsWhileHidden = plugin.managedApps()
        let istat = try XCTUnwrap(appsWhileHidden.first(where: { $0.bundleID == "com.bjango.istatmenus" }))
        XCTAssertEqual(istat.itemCount, 3)
        XCTAssertEqual(istat.subItems.map(\.itemTitle), ["CPU", "Network", "Sensors"])

        // Restore live items right before trigger (simulating macOS exposing items once temp-allowed).
        scanner.setItems(multiItems)
        let pressed = await plugin.triggerItem(id: "com.bjango.istatmenus#1")
        XCTAssertTrue(pressed)
        XCTAssertEqual(scanner.triggeredItemIDs(), ["com.bjango.istatmenus#1"])

        await plugin.deactivate()
    }

    /// TC-MB-105: Configurable auto-rehide policies (`onAppSwitch`, `manual`, `immediate`)
    /// govern post-trigger re-hiding deterministically without idle timers.
    @MainActor
    func testPhase1AutoRehidePoliciesOnAppSwitchAndManual() async throws {
        let scanner = MockMenuBarScanner(trusted: true)
        let assessment = MockMenuBarAssessmentController(loaded: true, compatible: true, detail: "ready")

        let plugin = WeaveMenuBarPlugin(
            scanner: scanner,
            assessmentController: assessment,
            spacerController: MockMenuBarSpacerController(),
            eligibilityProvider: { .eligible },
            macOSMajorVersionProvider: { 27 },
            ownBundleID: "com.primordialweave.WeavePivot",
            observeWorkspaceNotifications: false,
            triggerSettleDelayNanoseconds: 0
        )

        try await plugin.activate(context: makePluginContext())
        await plugin.setAppTier(.collected, for: "com.raycast.macos")
        await plugin.setAppTier(.collected, for: "com.docker.docker")
        await plugin.setSystemBarHidingEnabled(true)

        // 1. `.onAppSwitch`: stays allowed while user interacts with Raycast; re-hides immediately when switching to Finder.
        await plugin.setAutoRehidePolicy(.onAppSwitch)
        let pressedSwitch = await plugin.triggerItem(id: "com.raycast.macos#0")
        XCTAssertTrue(pressedSwitch)
        XCTAssertTrue(try XCTUnwrap(assessment.appliedAllowlists.last).contains("com.raycast.macos"))

        // Activating Raycast itself does NOT prematurely re-hide it.
        await plugin.handleFrontmostApplicationActivated(bundleID: "com.raycast.macos")
        XCTAssertTrue(try XCTUnwrap(assessment.appliedAllowlists.last).contains("com.raycast.macos"))

        // Switching to another app immediately re-hides Raycast.
        await plugin.handleFrontmostApplicationActivated(bundleID: "com.apple.finder")
        XCTAssertFalse(try XCTUnwrap(assessment.appliedAllowlists.last).contains("com.raycast.macos"))

        // 2. `.manual`: remains allowed after trigger without scheduling automatic re-hide.
        await plugin.setAutoRehidePolicy(.manual)
        let pressedManual = await plugin.triggerItem(id: "com.raycast.macos#0")
        XCTAssertTrue(pressedManual)
        XCTAssertTrue(try XCTUnwrap(assessment.appliedAllowlists.last).contains("com.raycast.macos"))
        await plugin.handleFrontmostApplicationActivated(bundleID: "com.apple.finder")
        XCTAssertTrue(try XCTUnwrap(assessment.appliedAllowlists.last).contains("com.raycast.macos"))

        // 3. `.immediate`: re-hides quickly (`0.8 s`) after trigger.
        await plugin.setAutoRehidePolicy(.immediate)
        await plugin.toggleTemporaryReveal()
        await plugin.toggleTemporaryReveal()
        let pressedImmediate = await plugin.triggerItem(id: "com.raycast.macos#0")
        XCTAssertTrue(pressedImmediate)
        try await Task.sleep(for: .milliseconds(1050))
        XCTAssertFalse(try XCTUnwrap(assessment.appliedAllowlists.last).contains("com.raycast.macos"))

        await plugin.deactivate()
    }

    @MainActor
    func testTriggeringOnlyHiddenAppAutoRehidesWithoutSuspending() async throws {
        let scanner = MockMenuBarScanner(trusted: true)
        let assessment = MockMenuBarAssessmentController(loaded: true, compatible: true, detail: "ready")
        let spacer = MockMenuBarSpacerController()

        let plugin = WeaveMenuBarPlugin(
            scanner: scanner,
            assessmentController: assessment,
            spacerController: spacer,
            eligibilityProvider: { .eligible },
            macOSMajorVersionProvider: { 27 },
            ownBundleID: "com.primordialweave.WeavePivot",
            observeWorkspaceNotifications: false,
            triggerSettleDelayNanoseconds: 0,
            triggerRehideDelayNanoseconds: 60_000_000
        )

        try await plugin.activate(context: makePluginContext())
        await plugin.toggleHideApp(bundleID: "com.raycast.macos")
        await plugin.setSystemBarHidingEnabled(true)
        XCTAssertTrue(assessment.isActive)

        // When the only hidden running app is triggered, Assessment Mode temporarily releases cleanly
        // (never calling suspendForSystemControl) and automatically re-activates once the timer expires.
        let pressed = await plugin.triggerItem(id: "com.raycast.macos#0")
        XCTAssertTrue(pressed)
        XCTAssertEqual(assessment.suspendCallCount, 0)
        XCTAssertFalse(assessment.isActive)

        try await Task.sleep(for: .milliseconds(140))
        XCTAssertTrue(assessment.isActive)
        XCTAssertFalse(try XCTUnwrap(assessment.appliedAllowlists.last).contains("com.raycast.macos"))

        await plugin.deactivate()
    }

    @MainActor
    func testExternalWindowPopoverIsNotAnchoredToIslandWindow() {
        let statusBarHost = NSWindow(
            contentRect: NSRect(x: 800, y: 800, width: 28, height: 24),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        let islandHost = NSWindow(
            contentRect: NSRect(x: 400, y: 800, width: 220, height: 38),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        let anchorView = NSView(frame: NSRect(x: 0, y: 0, width: 28, height: 24))
        statusBarHost.contentView = anchorView
        statusBarHost.orderFrontRegardless()
        let token = UUID()

        defer {
            JadePopoverPresenter.shared.releaseCache(token: token)
            statusBarHost.orderOut(nil)
            islandHost.orderOut(nil)
        }

        JadePopoverPresenter.shared.presentOrUpdate(
            token: token,
            from: anchorView,
            preferredEdge: .bottom,
            accentMaterial: .celadonJade,
            fromMenuBar: true,
            content: Text("Lianxing"),
            onDismiss: {}
        )

        XCTAssertTrue(JadePopoverPresenter.shared.isVisible)
        XCTAssertTrue(JadePopoverPresenter.shared.isAnchored(to: statusBarHost))
        XCTAssertFalse(JadePopoverPresenter.shared.isAnchored(to: islandHost))
        XCTAssertFalse(JadePopoverPresenter.shared.isAnchored(to: nil))
    }

    @MainActor
    func testSelectingLianxingPluginCompartmentSwitchesWarmTabDeckFromHub() async throws {
        let scanner = MockMenuBarScanner(trusted: true)
        let assessment = MockMenuBarAssessmentController(loaded: true, compatible: true, detail: "ready")
        let spacer = MockMenuBarSpacerController()
        let plugin = WeaveMenuBarPlugin(
            scanner: scanner,
            assessmentController: assessment,
            spacerController: spacer,
            eligibilityProvider: { .eligible },
            macOSMajorVersionProvider: { 27 },
            observeWorkspaceNotifications: false
        )
        try await plugin.activate(context: makePluginContext())
        defer { Task { await plugin.deactivate() } }

        let host = IslandStageHost(localize: { $0 }, onOpenHub: {}, onOpenSettings: {})
        host.onRenderIslandWidget = { pluginID, widgetID, size, _, isCompartment in
            guard pluginID == WeaveMenuBarPlugin.pluginID else { return nil }
            return await plugin.renderIslandWidget(
                widgetID: widgetID,
                size: size,
                isCompartment: isCompartment,
                fieldValues: [:]
            )
        }
        host.updateRegisteredIslandWidgets(plugin.islandWidgets)
        var prefs = IslandPreferences.defaults
        prefs.clickAction = .openCompact
        prefs.surfaceStyle = .celadonLustre
        prefs.rimPalette = .goldenWeft
        prefs.motionStyle = .fluidSpring
        prefs.widgetPlacements = [
            IslandWidgetPlacementConfig(
                widgetID: WeaveMenuBarPlugin.widgetID,
                pluginID: WeaveMenuBarPlugin.pluginID,
                enabled: true,
                size: .wide2x1,
                showInHub: false,
                showAsCompartment: true
            )
        ]
        host.applyIslandPreferences(prefs)
        host.install(liveMonitoring: false)
        defer { host.shutDown() }

        func collectStrings(in element: Any, depth: Int = 0) -> [String] {
            guard depth < 14 else { return [] }
            var out: [String] = []
            if let view = element as? NSView {
                if let label = view.accessibilityLabel(), !label.isEmpty { out.append(label) }
                if let title = view.accessibilityTitle(), !title.isEmpty { out.append(title) }
                if let val = view.accessibilityValue() as? String, !val.isEmpty { out.append(val) }
                for child in (view.accessibilityChildren() ?? []) {
                    out.append(contentsOf: collectStrings(in: child, depth: depth + 1))
                }
                for sub in view.subviews {
                    out.append(contentsOf: collectStrings(in: sub, depth: depth + 1))
                }
            } else if let acc = element as? NSAccessibilityProtocol {
                if let label = acc.accessibilityLabel(), !label.isEmpty { out.append(label) }
                if let title = acc.accessibilityTitle(), !title.isEmpty { out.append(title) }
                if let val = acc.accessibilityValue() as? String, !val.isEmpty { out.append(val) }
                for child in (acc.accessibilityChildren() ?? []) {
                    out.append(contentsOf: collectStrings(in: child, depth: depth + 1))
                }
            }
            return out
        }

        let panelRoot = try XCTUnwrap(host.panel?.contentView)

        // Sequence 1: dormant -> compact -> expanded (Hub) -> Lianxing
        host.handleIslandTap()
        try await Task.sleep(for: .milliseconds(150))
        host.selectCompartment(.hub)
        await host.refreshActiveIslandWidgetSnapshotsNow()
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertNil(host.context.activePluginCompartmentID)

        host.selectPluginCompartment(WeaveMenuBarPlugin.widgetID)
        await host.refreshActiveIslandWidgetSnapshotsNow()
        try await Task.sleep(for: .milliseconds(400))

        XCTAssertEqual(host.context.activePluginCompartmentID, WeaveMenuBarPlugin.widgetID)
        let lianxingStrings = collectStrings(in: panelRoot)
        XCTAssertTrue(
            lianxingStrings.contains(where: { $0.contains("Raycast") || $0.contains("menubar") || $0.contains("Docker") }),
            "Seq1 visible Lianxing stage should render MenuBarDeck items, got: \(Array(Set(lianxingStrings)).prefix(20))"
        )

        // Sequence 2: Lianxing -> Hub -> Lianxing (warm cache round-trip)
        host.selectCompartment(.hub)
        try await Task.sleep(for: .milliseconds(250))
        XCTAssertNil(host.context.activePluginCompartmentID)
        host.selectPluginCompartment(WeaveMenuBarPlugin.widgetID)
        try await Task.sleep(for: .milliseconds(250))
        XCTAssertEqual(host.context.activePluginCompartmentID, WeaveMenuBarPlugin.widgetID)

        // Sequence 3: Lianxing -> collapse to dormant -> expand to Hub -> switch to Lianxing
        host.collapseForExternalStage()
        try await Task.sleep(for: .milliseconds(250))
        host.selectCompartment(.hub)
        try await Task.sleep(for: .milliseconds(250))
        host.selectPluginCompartment(WeaveMenuBarPlugin.widgetID)
        try await Task.sleep(for: .milliseconds(350))
        XCTAssertEqual(host.context.activePluginCompartmentID, WeaveMenuBarPlugin.widgetID)
        let strings3 = collectStrings(in: panelRoot)
        XCTAssertTrue(
            strings3.contains(where: { $0.contains("Raycast") || $0.contains("menubar") || $0.contains("Docker") }),
            "Seq3 after collapse+re-expand, visible Lianxing stage should render MenuBarDeck, got: \(Array(Set(strings3)).prefix(20))"
        )

        // Sequence 4: dormant -> selectPluginCompartment directly (open from menubar icon)
        host.collapseForExternalStage()
        try await Task.sleep(for: .milliseconds(250))
        host.selectPluginCompartment(WeaveMenuBarPlugin.widgetID)
        await host.refreshActiveIslandWidgetSnapshotsNow()
        try await Task.sleep(for: .milliseconds(350))
        XCTAssertEqual(host.context.activePluginCompartmentID, WeaveMenuBarPlugin.widgetID)
        let strings4 = collectStrings(in: panelRoot)
        XCTAssertTrue(
            strings4.contains(where: { $0.contains("Raycast") || $0.contains("menubar") || $0.contains("Docker") }),
            "Seq4 direct dormant->Lianxing open should render MenuBarDeck, got: \(Array(Set(strings4)).prefix(20))"
        )
    }

    @MainActor
    func testHiddenRunningAppRemovedFromAXScanRemainsClickableAndReprobesOnTrigger() async throws {
        let netease = MenuBarItemEntry(
            id: "com.netease.163music#0",
            bundleID: "com.netease.163music",
            appName: "网易云音乐",
            appBundlePath: "/Applications/NeteaseMusic.app",
            itemTitle: "网易云音乐",
            pid: 5101,
            isOverflowed: false,
            isSystemApp: false,
            itemIndex: 0
        )
        let claude = MenuBarItemEntry(
            id: "com.anthropic.claudefordesktop#0",
            bundleID: "com.anthropic.claudefordesktop",
            appName: "Claude",
            appBundlePath: "/Applications/Claude.app",
            itemTitle: "Claude",
            pid: 5102,
            isOverflowed: false,
            isSystemApp: false,
            itemIndex: 0
        )
        let docker = MenuBarItemEntry(
            id: "com.docker.docker#0",
            bundleID: "com.docker.docker",
            appName: "Docker Desktop",
            appBundlePath: "/Applications/Docker.app",
            itemTitle: "Docker Desktop",
            pid: 5103,
            isOverflowed: false,
            isSystemApp: false,
            itemIndex: 0
        )

        final class AssessmentAwareScanner: MenuBarScanning, @unchecked Sendable {
            private let lock = NSLock()
            private var visibleItems: [MenuBarItemEntry]
            private var running: Set<String>
            private var triggered: [MenuBarItemEntry] = []
            private var scanCalls = 0
            var dynamicScanProvider: (@Sendable () async -> [MenuBarItemEntry])?

            init(visibleItems: [MenuBarItemEntry], running: Set<String>) {
                self.visibleItems = visibleItems
                self.running = running
            }

            func isAccessibilityTrusted() -> Bool { true }
            func requestAccessibilityTrust() -> Bool { true }
            func runningApplicationBundleIDs() -> Set<String> { lock.withLock { running } }

            func scanMenuBarItems() async -> [MenuBarItemEntry] {
                lock.withLock { scanCalls += 1 }
                if let provider = dynamicScanProvider {
                    return await provider()
                }
                return lock.withLock { visibleItems }
            }

            func triggerItem(_ item: MenuBarItemEntry) async -> Bool {
                lock.withLock { triggered.append(item) }
                return true
            }

            func setVisibleItems(_ items: [MenuBarItemEntry]) {
                lock.withLock { visibleItems = items }
            }

            func triggeredEntries() -> [MenuBarItemEntry] { lock.withLock { triggered } }
            func scanCount() -> Int { lock.withLock { scanCalls } }
        }

        // Seed persisted state with an already-hidden running app (Claude) and a hidden non-running app (QuitApp).
        let dataDir = InMemoryPluginDataDirectoryBroker()
        let seededState = MenuBarPersistedState(
            hiddenBundleIDs: ["com.anthropic.claudefordesktop", "com.example.quitapp"],
            knownBundleIDs: ["com.anthropic.claudefordesktop", "com.example.quitapp"],
            knownAppNames: [
                "com.anthropic.claudefordesktop": "Claude",
                "com.example.quitapp": "QuitApp",
            ],
            systemBarHidingEnabled: true,
            autoHideNewApps: false,
            enginePreference: .automatic
        )
        try await dataDir.writeFile(JSONEncoder().encode(seededState), relativePath: "menubar-state-v1.json")

        let scanner = AssessmentAwareScanner(
            visibleItems: [netease, docker],
            running: ["com.netease.163music", "com.anthropic.claudefordesktop", "com.docker.docker"]
        )
        let assessment = MockMenuBarAssessmentController(loaded: true, compatible: true, detail: "ready")
        let spacer = MockMenuBarSpacerController()
        let plugin = WeaveMenuBarPlugin(
            scanner: scanner,
            assessmentController: assessment,
            spacerController: spacer,
            eligibilityProvider: { .eligible },
            macOSMajorVersionProvider: { 27 },
            observeWorkspaceNotifications: false,
            triggerSettleDelayNanoseconds: 0,
            triggerRehideDelayNanoseconds: 120_000_000
        )
        let services = PluginContextServices(dataDirectory: dataDir)
        try await plugin.activate(context: makePluginContext(services: services))
        defer { Task { await plugin.deactivate() } }

        // Initial scan discovers Netease + Docker; then user hides Netease and macOS 27 removes Netease from AX scan.
        await plugin.performScan(refreshHost: false)
        await plugin.toggleHideApp(bundleID: "com.netease.163music", refreshHost: false)
        scanner.setVisibleItems([docker])
        await plugin.performScan(refreshHost: false)

        let apps = plugin.managedApps()
        let neteaseApp = try XCTUnwrap(apps.first(where: { $0.bundleID == "com.netease.163music" }))
        let claudeApp = try XCTUnwrap(apps.first(where: { $0.bundleID == "com.anthropic.claudefordesktop" }))
        let quitApp = try XCTUnwrap(apps.first(where: { $0.bundleID == "com.example.quitapp" }))

        XCTAssertTrue(neteaseApp.isRunning)
        XCTAssertEqual(neteaseApp.primaryItemID, netease.id, "Cached hidden running app must stay clickable")
        XCTAssertEqual(neteaseApp.appBundlePath, "/Applications/NeteaseMusic.app")

        XCTAssertTrue(claudeApp.isRunning)
        XCTAssertEqual(
            claudeApp.primaryItemID,
            "bundle:com.anthropic.claudefordesktop",
            "Persisted hidden running app without prior scan must expose a synthetic clickable item ID"
        )

        XCTAssertFalse(quitApp.isRunning)
        XCTAssertNil(quitApp.primaryItemID, "Non-running hidden app must remain disabled")

        // When Assessment Mode temporarily allows Claude, macOS exposes Claude's live status item on re-probe.
        scanner.dynamicScanProvider = { [assessment] in
            let allowed = await MainActor.run { assessment.appliedAllowlists.last ?? [] }
            var items = [docker]
            if allowed.contains("com.anthropic.claudefordesktop") {
                items.append(claude)
            }
            if allowed.contains("com.netease.163music") {
                items.append(netease)
            }
            return items
        }

        // Triggering Claude (never in discoveredItems) must temporarily allow ONLY Claude, re-probe live AX item,
        // keep Netease hidden, trigger Claude, and auto-rehide Claude afterwards.
        let triggeredClaude = await plugin.triggerItem(id: try XCTUnwrap(claudeApp.primaryItemID))
        XCTAssertTrue(triggeredClaude)
        XCTAssertEqual(scanner.triggeredEntries().last?.id, claude.id)
        XCTAssertTrue(assessment.isActive)
        XCTAssertTrue((assessment.appliedAllowlists.last ?? []).contains("com.anthropic.claudefordesktop"))
        XCTAssertFalse((assessment.appliedAllowlists.last ?? []).contains("com.netease.163music"))

        try await Task.sleep(nanoseconds: 250_000_000)
        XCTAssertTrue(assessment.isActive)
        XCTAssertFalse((assessment.appliedAllowlists.last ?? []).contains("com.anthropic.claudefordesktop"))
        XCTAssertFalse((assessment.appliedAllowlists.last ?? []).contains("com.netease.163music"))

        // Triggering Netease (cached from earlier scan) must also work cleanly while Claude stays hidden.
        let triggeredNetease = await plugin.triggerItem(id: try XCTUnwrap(neteaseApp.primaryItemID))
        XCTAssertTrue(triggeredNetease)
        XCTAssertEqual(scanner.triggeredEntries().last?.id, netease.id)
        XCTAssertFalse((assessment.appliedAllowlists.last ?? []).contains("com.anthropic.claudefordesktop"))

        try await Task.sleep(nanoseconds: 250_000_000)
        XCTAssertFalse((assessment.appliedAllowlists.last ?? []).contains("com.netease.163music"))
    }

    @MainActor
    func testObsidianGoldPopoverForcesObsidianAccentAndTooltipStyleRegardlessOfCeladonTheme() {
        @MainActor
        final class EnvironmentProbe {
            var accentMaterial: JadeMaterial?
            var surfacePalette: JadeSurfacePalette?
            var tooltipStyle: JadeTooltipVisualStyle?
        }

        struct ProbeView: View {
            @Environment(\.jadeAccentMaterial) private var accentMaterial
            @Environment(\.jadeSurfacePalette) private var surfacePalette
            @Environment(\.jadeTooltipVisualStyle) private var tooltipStyle
            let probe: EnvironmentProbe

            var body: some View {
                Color.clear
                    .frame(width: 120, height: 60)
                    .onAppear {
                        probe.accentMaterial = accentMaterial
                        probe.surfacePalette = surfacePalette
                        probe.tooltipStyle = tooltipStyle
                    }
            }
        }

        let hostWindow = NSWindow(
            contentRect: NSRect(x: 320, y: 320, width: 200, height: 120),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        hostWindow.isReleasedWhenClosed = false
        let anchorView = NSView(frame: NSRect(x: 40, y: 40, width: 24, height: 22))
        hostWindow.contentView?.addSubview(anchorView)
        hostWindow.orderFront(nil)
        defer {
            JadePopoverPresenter.shared.dismiss()
            hostWindow.orderOut(nil)
        }

        let probe = EnvironmentProbe()
        let token = UUID()
        JadePopoverPresenter.shared.presentOrUpdate(
            token: token,
            from: anchorView,
            preferredEdge: .bottom,
            accentMaterial: .imperialEmerald,
            colorSchemeOverride: .dark,
            surfacePalette: .obsidianGold,
            fromMenuBar: true,
            content: ProbeView(probe: probe),
            onDismiss: {}
        )
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))

        XCTAssertEqual(probe.accentMaterial, .obsidianGold)
        XCTAssertEqual(probe.surfacePalette, .obsidianGold)
        XCTAssertEqual(probe.tooltipStyle, .obsidianGold)
    }

    // MARK: - Phase 2: Display-Aware Profiles (`MB-P2-01` / `TC-MB-201`)

    @MainActor
    func testDisplayAwareProfileSwitchesOnTopologyAndDeduplicates() async throws {
        // 1. Pure display classification rules
        XCTAssertEqual(
            MenuBarDisplayEnvironment.classify(hasPhysicalNotch: true, screenWidthPoints: 1512),
            .notchCompact
        )
        XCTAssertEqual(
            MenuBarDisplayEnvironment.classify(hasPhysicalNotch: true, screenWidthPoints: 1728),
            .notchCompact
        )
        XCTAssertEqual(
            MenuBarDisplayEnvironment.classify(hasPhysicalNotch: false, screenWidthPoints: 1440),
            .notchCompact
        )
        XCTAssertEqual(
            MenuBarDisplayEnvironment.classify(hasPhysicalNotch: false, screenWidthPoints: 1600),
            .externalWide
        )
        XCTAssertEqual(
            MenuBarDisplayEnvironment.classify(hasPhysicalNotch: false, screenWidthPoints: 2560),
            .externalWide
        )

        // 2. Runtime display profile transitions without mutating persisted tiers
        let scanner = MockMenuBarScanner(trusted: true)
        let assessment = MockMenuBarAssessmentController(loaded: true, compatible: true, detail: "ready")
        let spacer = MockMenuBarSpacerController()
        let plugin = WeaveMenuBarPlugin(
            scanner: scanner,
            assessmentController: assessment,
            spacerController: spacer,
            eligibilityProvider: { .eligible },
            macOSMajorVersionProvider: { 27 },
            displayEnvironmentProvider: { .notchCompact },
            ownBundleID: "com.primordialweave.WeavePivot",
            observeWorkspaceNotifications: false
        )

        try await plugin.activate(context: makePluginContext())
        await plugin.setAppTier(.collected, for: "com.raycast.macos")
        await plugin.setAppTier(.alwaysHidden, for: "com.docker.docker")
        await plugin.setSystemBarHidingEnabled(true)

        // On `.notchCompact`, both Raycast (collected) and Docker (alwaysHidden) are hidden.
        let compactAllowlist = try XCTUnwrap(assessment.appliedAllowlists.last)
        XCTAssertFalse(compactAllowlist.contains("com.raycast.macos"))
        XCTAssertFalse(compactAllowlist.contains("com.docker.docker"))

        // Switch wide display policy to `.onlyAlwaysHidden`, then flip display to `.externalWide`:
        // Raycast is released on the wide display, Docker stays hidden, persisted hiddenBundleIDs stays intact.
        await plugin.setWideDisplayPolicy(.onlyAlwaysHidden)
        let callsBeforeWideFlip = assessment.appliedAllowlists.count
        await plugin.handleDisplayEnvironmentChanged(.externalWide)
        XCTAssertEqual(assessment.appliedAllowlists.count, callsBeforeWideFlip + 1)

        let wideAllowlist = try XCTUnwrap(assessment.appliedAllowlists.last)
        XCTAssertTrue(wideAllowlist.contains("com.raycast.macos"))
        XCTAssertFalse(wideAllowlist.contains("com.docker.docker"))
        XCTAssertTrue(plugin.currentPersistedState().hiddenBundleIDs.contains("com.raycast.macos"))
        XCTAssertEqual(plugin.currentSnapshot().displayEnvironment, .externalWide)

        // Redundant `.externalWide` notifications are deduplicated (zero extra engine calls).
        let callsAfterWideFlip = assessment.appliedAllowlists.count
        await plugin.handleDisplayEnvironmentChanged(.externalWide)
        XCTAssertEqual(assessment.appliedAllowlists.count, callsAfterWideFlip)

        // Custom wide display profile hides ONLY `wideDisplayHiddenBundleIDs` + `.alwaysHidden`.
        await plugin.setWideDisplayPolicy(.customProfile, customHiddenBundleIDs: ["com.1password.1password"])
        let customWideAllowlist = try XCTUnwrap(assessment.appliedAllowlists.last)
        XCTAssertTrue(customWideAllowlist.contains("com.raycast.macos"))
        XCTAssertFalse(customWideAllowlist.contains("com.1password.1password"))
        XCTAssertFalse(customWideAllowlist.contains("com.docker.docker"))

        // Unplugging external display back to `.notchCompact` restores Raycast hidden & 1Password visible.
        await plugin.handleDisplayEnvironmentChanged(.notchCompact)
        let restoredAllowlist = try XCTUnwrap(assessment.appliedAllowlists.last)
        XCTAssertFalse(restoredAllowlist.contains("com.raycast.macos"))
        XCTAssertTrue(restoredAllowlist.contains("com.1password.1password"))
        XCTAssertFalse(restoredAllowlist.contains("com.docker.docker"))

        await plugin.deactivate()
    }

    // MARK: - Phase 2: WorkspaceProfile & Mist Shield Linkage (`MB-P2-02` / `TC-MB-202`)

    @MainActor
    func testWorkspaceProfileAndMistShieldEventBusLinkageRestoresCleanly() async throws {
        let eventBus = KernelEventBus()
        let services = PluginContextServices(eventBus: eventBus)
        let scanner = MockMenuBarScanner(trusted: true)
        let assessment = MockMenuBarAssessmentController(loaded: true, compatible: true, detail: "ready")
        let spacer = MockMenuBarSpacerController()

        let plugin = WeaveMenuBarPlugin(
            scanner: scanner,
            assessmentController: assessment,
            spacerController: spacer,
            eligibilityProvider: { .eligible },
            macOSMajorVersionProvider: { 27 },
            ownBundleID: "com.primordialweave.WeavePivot",
            observeWorkspaceNotifications: false
        )

        try await plugin.activate(context: makePluginContext(services: services))
        await plugin.setAppTier(.pinnedVisible, for: "com.raycast.macos")
        await plugin.setAppTier(.collected, for: "com.docker.docker")
        await plugin.setSystemBarHidingEnabled(true)

        // Baseline: Raycast visible, Docker hidden, 1Password visible.
        let baseline = try XCTUnwrap(assessment.appliedAllowlists.last)
        XCTAssertTrue(baseline.contains("com.raycast.macos"))
        XCTAssertFalse(baseline.contains("com.docker.docker"))
        XCTAssertTrue(baseline.contains("com.1password.1password"))

        // 1. Publishing `.workspaceProfileChanged("focusPresentation")` hides ALL third-party apps
        //    while keeping `ownBundleID` and `com.apple.*` intact.
        await eventBus.publish(.workspaceProfileChanged(profileID: "focusPresentation"))
        try await Task.sleep(for: .milliseconds(80))

        let focusAllowlist = try XCTUnwrap(assessment.appliedAllowlists.last)
        XCTAssertFalse(focusAllowlist.contains("com.raycast.macos"))
        XCTAssertFalse(focusAllowlist.contains("com.docker.docker"))
        XCTAssertFalse(focusAllowlist.contains("com.1password.1password"))
        XCTAssertTrue(focusAllowlist.contains("com.primordialweave.WeavePivot"))
        XCTAssertTrue(focusAllowlist.contains("com.apple.controlcenter"))
        // Persisted state must NOT be mutated by scenario overlay.
        XCTAssertEqual(plugin.currentPersistedState().tier(for: "com.raycast.macos"), .pinnedVisible)

        // Switching back to `"allRound"` atomically restores the user's original layout.
        await eventBus.publish(.workspaceProfileChanged(profileID: "allRound"))
        try await Task.sleep(for: .milliseconds(80))

        let restoredAfterFocus = try XCTUnwrap(assessment.appliedAllowlists.last)
        XCTAssertTrue(restoredAfterFocus.contains("com.raycast.macos"))
        XCTAssertFalse(restoredAfterFocus.contains("com.docker.docker"))
        XCTAssertTrue(restoredAfterFocus.contains("com.1password.1password"))

        // 2. Mist Shield `.hideAdditionalApps` adds specific sensitive apps strictly (even under Temporary Reveal).
        await plugin.setMistShieldPolicy(.hideAdditionalApps, additionalHiddenBundleIDs: ["com.raycast.macos"])
        await eventBus.publish(.mistShieldChanged(enabled: true))
        try await Task.sleep(for: .milliseconds(80))

        let mistAdditional = try XCTUnwrap(assessment.appliedAllowlists.last)
        XCTAssertFalse(mistAdditional.contains("com.raycast.macos"))
        XCTAssertFalse(mistAdditional.contains("com.docker.docker"))
        XCTAssertTrue(mistAdditional.contains("com.1password.1password"))

        // Temporary Reveal releases regular `.collected` (Docker), but Mist Shield strict overlay (Raycast) stays hidden!
        await plugin.toggleTemporaryReveal()
        let revealedUnderMist = try XCTUnwrap(assessment.appliedAllowlists.last)
        XCTAssertFalse(revealedUnderMist.contains("com.raycast.macos"))
        XCTAssertTrue(revealedUnderMist.contains("com.docker.docker"))
        await plugin.toggleTemporaryReveal()

        // 3. Mist Shield `.hideAllThirdParty` hides all third-party apps; exiting Mist Shield restores atomically.
        await plugin.setMistShieldPolicy(.hideAllThirdParty)
        let mistAll = try XCTUnwrap(assessment.appliedAllowlists.last)
        XCTAssertFalse(mistAll.contains("com.raycast.macos"))
        XCTAssertFalse(mistAll.contains("com.1password.1password"))

        await eventBus.publish(.mistShieldChanged(enabled: false))
        try await Task.sleep(for: .milliseconds(80))

        let restoredAfterMist = try XCTUnwrap(assessment.appliedAllowlists.last)
        XCTAssertTrue(restoredAfterMist.contains("com.raycast.macos"))
        XCTAssertFalse(restoredAfterMist.contains("com.docker.docker"))
        XCTAssertTrue(restoredAfterMist.contains("com.1password.1password"))
        XCTAssertEqual(plugin.currentPersistedState().tier(for: "com.raycast.macos"), .pinnedVisible)

        await plugin.deactivate()
    }

    // MARK: - Phase 2: Zero-Polling Smart Triggers (`MB-P2-03` / `TC-MB-203`)

    @MainActor
    func testNotchOverflowAutoHideTriggerRespectsDisplayAndOverflow() async throws {
        let nonOverflowed = [
            MenuBarItemEntry(
                id: "com.raycast.macos#0",
                bundleID: "com.raycast.macos",
                appName: "Raycast",
                itemTitle: "Raycast",
                pid: 4001,
                isOverflowed: false
            ),
        ]
        let overflowed = [
            MenuBarItemEntry(
                id: "com.raycast.macos#0",
                bundleID: "com.raycast.macos",
                appName: "Raycast",
                itemTitle: "Raycast",
                pid: 4001,
                isOverflowed: true
            ),
        ]

        let scanner = MockMenuBarScanner(trusted: true, items: nonOverflowed)
        let assessment = MockMenuBarAssessmentController(loaded: true, compatible: true, detail: "ready")
        let spacer = MockMenuBarSpacerController()
        let plugin = WeaveMenuBarPlugin(
            scanner: scanner,
            assessmentController: assessment,
            spacerController: spacer,
            eligibilityProvider: { .eligible },
            macOSMajorVersionProvider: { 27 },
            displayEnvironmentProvider: { .notchCompact },
            ownBundleID: "com.primordialweave.WeavePivot",
            observeWorkspaceNotifications: false
        )

        try await plugin.activate(context: makePluginContext())
        await plugin.setAutoHidePolicy(.onNotchOverflow)
        await plugin.setAppTier(.pinnedVisible, for: "com.example.pinned")

        // 1. Compact notch display with NO overflowed items → new app is NOT auto-collected.
        await plugin.handleApplicationLaunched(bundleID: "com.example.nooverflow", appName: "NoOverflow")
        XCTAssertEqual(plugin.currentPersistedState().tier(for: "com.example.nooverflow"), .pinnedVisible)

        // 2. Wide display even WITH overflowed items → new app is NOT auto-collected.
        scanner.setItems(overflowed)
        await plugin.performScan(refreshHost: false)
        await plugin.handleDisplayEnvironmentChanged(.externalWide)
        await plugin.handleApplicationLaunched(bundleID: "com.example.wideapp", appName: "WideApp")
        XCTAssertEqual(plugin.currentPersistedState().tier(for: "com.example.wideapp"), .pinnedVisible)

        // 3. Compact notch display WITH overflowed items → newly launched third-party app IS auto-collected,
        //    while `.pinnedVisible` and `com.apple.*` remain exempt.
        await plugin.handleDisplayEnvironmentChanged(.notchCompact)
        await plugin.handleApplicationLaunched(bundleID: "com.example.overflownew", appName: "OverflowNew")
        await plugin.handleApplicationLaunched(bundleID: "com.example.pinned", appName: "Pinned")
        await plugin.handleApplicationLaunched(bundleID: "com.apple.TextEdit", appName: "TextEdit")

        XCTAssertEqual(plugin.currentPersistedState().tier(for: "com.example.overflownew"), .collected)
        XCTAssertEqual(plugin.currentPersistedState().tier(for: "com.example.pinned"), .pinnedVisible)
        XCTAssertFalse(plugin.currentPersistedState().allHiddenBundleIDs.contains("com.apple.TextEdit"))

        await plugin.deactivate()
    }

    @MainActor
    func testBatteryRevealTriggerReleasesPowerAppsAndMistOverrides() async throws {
        // 1. Pure power state classifier
        XCTAssertEqual(
            MenuBarProfileEngine.classifyPowerState(isOnBattery: false, batteryPercentage: 100, isLowPowerModeEnabled: false),
            .acPower
        )
        XCTAssertEqual(
            MenuBarProfileEngine.classifyPowerState(isOnBattery: true, batteryPercentage: 78, isLowPowerModeEnabled: false),
            .battery
        )
        XCTAssertEqual(
            MenuBarProfileEngine.classifyPowerState(isOnBattery: true, batteryPercentage: 20, isLowPowerModeEnabled: false),
            .lowBattery
        )
        XCTAssertEqual(
            MenuBarProfileEngine.classifyPowerState(isOnBattery: true, batteryPercentage: 85, isLowPowerModeEnabled: true),
            .lowBattery
        )

        // 2. Event-driven battery release & AC re-hide without mutating persisted hiddenBundleIDs
        let batteryItems = MockMenuBarScanner.sampleItems() + [
            MenuBarItemEntry(
                id: "com.bjango.istatmenus#0",
                bundleID: "com.bjango.istatmenus",
                appName: "iStat Menus",
                itemTitle: "iStat Menus",
                pid: 4199,
                isOverflowed: false
            ),
        ]
        let scanner = MockMenuBarScanner(trusted: true, items: batteryItems)
        let assessment = MockMenuBarAssessmentController(loaded: true, compatible: true, detail: "ready")
        let spacer = MockMenuBarSpacerController()
        let plugin = WeaveMenuBarPlugin(
            scanner: scanner,
            assessmentController: assessment,
            spacerController: spacer,
            eligibilityProvider: { .eligible },
            macOSMajorVersionProvider: { 27 },
            powerStateProvider: { .acPower },
            ownBundleID: "com.primordialweave.WeavePivot",
            observeWorkspaceNotifications: false
        )

        try await plugin.activate(context: makePluginContext())
        await plugin.setAppTier(.collected, for: "com.bjango.istatmenus")
        await plugin.setAppTier(.collected, for: "com.docker.docker")
        await plugin.setSystemBarHidingEnabled(true)
        await plugin.setBatteryRevealEnabled(true, visibleBundleIDs: ["com.bjango.istatmenus"])

        // On AC power, both iStat Menus and Docker are hidden.
        let acAllowlist = try XCTUnwrap(assessment.appliedAllowlists.last)
        XCTAssertFalse(acAllowlist.contains("com.bjango.istatmenus"))
        XCTAssertFalse(acAllowlist.contains("com.docker.docker"))

        // Switching to `.battery` releases iStat Menus while keeping Docker hidden and persisted state intact.
        await plugin.handlePowerStateChanged(.battery)
        let batteryAllowlist = try XCTUnwrap(assessment.appliedAllowlists.last)
        XCTAssertTrue(batteryAllowlist.contains("com.bjango.istatmenus"))
        XCTAssertFalse(batteryAllowlist.contains("com.docker.docker"))
        XCTAssertEqual(plugin.currentPersistedState().tier(for: "com.bjango.istatmenus"), .collected)
        XCTAssertEqual(plugin.currentSnapshot().powerState, .battery)

        // Mist Shield `.hideAllThirdParty` overrides battery release so privacy always wins.
        await plugin.setMistShieldPolicy(.hideAllThirdParty)
        await plugin.handleMistShieldChanged(true)
        let mistBatteryAllowlist = try XCTUnwrap(assessment.appliedAllowlists.last)
        XCTAssertFalse(mistBatteryAllowlist.contains("com.bjango.istatmenus"))

        await plugin.handleMistShieldChanged(false)
        XCTAssertTrue(try XCTUnwrap(assessment.appliedAllowlists.last).contains("com.bjango.istatmenus"))

        // Plugging back into AC power immediately re-hides iStat Menus.
        await plugin.handlePowerStateChanged(.acPower)
        XCTAssertFalse(try XCTUnwrap(assessment.appliedAllowlists.last).contains("com.bjango.istatmenus"))

        await plugin.deactivate()
    }

    func testPhase2PersistedStateDecodesLegacyJSONAndRoundTrips() throws {
        let legacyJSON = """
        {
          "hiddenBundleIDs": ["com.raycast.macos"],
          "knownBundleIDs": ["com.raycast.macos"],
          "knownAppNames": {"com.raycast.macos": "Raycast"},
          "pinnedBundleIDs": [],
          "systemBarHidingEnabled": true,
          "autoHideNewApps": true,
          "enginePreference": "automatic"
        }
        """.data(using: .utf8)!

        let decodedLegacy = try JSONDecoder().decode(MenuBarPersistedState.self, from: legacyJSON)
        XCTAssertEqual(decodedLegacy.autoHidePolicy, .always)
        XCTAssertTrue(decodedLegacy.autoHideNewApps)
        XCTAssertEqual(decodedLegacy.wideDisplayPolicy, .followDefault)
        XCTAssertEqual(decodedLegacy.mistShieldPolicy, .hideAllThirdParty)
        XCTAssertTrue(decodedLegacy.scenarioLinkageEnabled)
        XCTAssertFalse(decodedLegacy.batteryRevealEnabled)

        var full = decodedLegacy
        full.wideDisplayPolicy = .customProfile
        full.wideDisplayHiddenBundleIDs = ["com.docker.docker"]
        full.mistShieldPolicy = .hideAdditionalApps
        full.mistShieldHiddenBundleIDs = ["com.tencent.xinWeChat"]
        full.scenarioBindings["coding"] = MenuBarScenarioProfileBinding(
            mode: .customSet,
            customHiddenBundleIDs: ["com.raycast.macos"]
        )
        full.autoHidePolicy = .onNotchOverflow
        full.batteryRevealEnabled = true
        full.batteryVisibleBundleIDs = ["com.apphousekitchen.aldente-pro"]

        let encoded = try JSONEncoder().encode(full)
        let roundTripped = try JSONDecoder().decode(MenuBarPersistedState.self, from: encoded)
        XCTAssertEqual(roundTripped, full)
    }

    // MARK: - Phase 3 Tests (`MB-P3-01` ～ `MB-P3-03`)

    /// `TC-MB-301`: Compact Star Grid fits 24+ apps on first screen without scrolling,
    /// persists `deckDisplayMode` across restarts, and respects Reduce Transparency & Reduce Motion.
    @MainActor
    func testPhase3DualViewStarGridFits24PlusAppsAndPersistsMode() async throws {
        // 1. Verify first-screen capacity for both Popover (520 - 24 = 496 x standalonePopoverViewportHeight) and Island (540 - 24 = 516 x islandCompartmentViewportHeight).
        let popoverCapacity = JadeObsidianMenuBarDeckView.starGridFirstScreenCapacity(
            viewportWidth: 496,
            viewportHeight: JadeObsidianMenuBarDeckView.standalonePopoverViewportHeight
        )
        let islandCapacity = JadeObsidianMenuBarDeckView.starGridFirstScreenCapacity(
            viewportWidth: 516,
            viewportHeight: JadeObsidianMenuBarDeckView.islandCompartmentViewportHeight
        )
        XCTAssertGreaterThanOrEqual(popoverCapacity, 24, "Popover star grid must fit 24+ apps on first screen without scrolling")
        XCTAssertGreaterThanOrEqual(islandCapacity, 24, "Island star grid must fit 24+ apps on first screen without scrolling")

        // 2. Seed 26 third-party apps and switch to `.compactStarGrid` via widget action.
        let dataDir = InMemoryPluginDataDirectoryBroker()
        var items: [MenuBarItemEntry] = []
        items.reserveCapacity(26)
        for idx in 1...26 {
            let bundleID = "com.example.star\(idx)"
            let name = "StarApp \(idx)"
            items.append(
                MenuBarItemEntry(
                    id: "\(bundleID)#0",
                    bundleID: bundleID,
                    appName: name,
                    itemTitle: name,
                    pid: Int32(3000 + idx),
                    isOverflowed: idx % 5 == 0,
                    itemIndex: 0
                )
            )
        }
        let running = Set(items.map(\.bundleID))
        let scanner = MockMenuBarScanner(trusted: true, items: items, runningBundleIDs: running)
        let services = PluginContextServices(dataDirectory: dataDir)

        let plugin1 = WeaveMenuBarPlugin(
            scanner: scanner,
            assessmentController: MockMenuBarAssessmentController(loaded: true, compatible: true, detail: "ready"),
            spacerController: MockMenuBarSpacerController(),
            eligibilityProvider: { .eligible },
            macOSMajorVersionProvider: { 27 },
            observeWorkspaceNotifications: false
        )
        try await plugin1.activate(context: makePluginContext(services: services))
        await plugin1.setAppTier(.collected, for: "com.example.star1", refreshHost: false)
        await plugin1.setAppTier(.alwaysHidden, for: "com.example.star2", refreshHost: false)
        await plugin1.toggleFavoritePin(bundleID: "com.example.star3", refreshHost: false)

        let defaultSnapshot = await plugin1.renderIslandWidget(
            widgetID: WeaveMenuBarPlugin.widgetID,
            size: .canvas2x2,
            mode: .live,
            isCompartment: true,
            fieldValues: [:]
        )
        let defaultDeck = try unwrapMenuBarDeck(from: defaultSnapshot)
        XCTAssertEqual(defaultDeck.displayMode, JadeMenuBarDeckDisplayMode.detailedList)
        XCTAssertEqual(defaultDeck.items.count, 26)

        let rawToggledSnapshot = await plugin1.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: WeaveMenuBarPlugin.pluginID,
                surfaceID: WeaveMenuBarPlugin.widgetID,
                actionID: WeaveMenuBarPlugin.ActionID.setDisplayModePrefix + MenuBarDeckDisplayMode.compactStarGrid.rawValue
            ),
            widgetID: WeaveMenuBarPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        let toggledSnapshot = try XCTUnwrap(rawToggledSnapshot)
        let starDeck = try unwrapMenuBarDeck(from: toggledSnapshot)
        XCTAssertEqual(starDeck.displayMode, JadeMenuBarDeckDisplayMode.compactStarGrid)
        await plugin1.deactivate()

        // 3. Restart plugin against same persisted store and confirm `.compactStarGrid` survived.
        let plugin2 = WeaveMenuBarPlugin(
            scanner: scanner,
            assessmentController: MockMenuBarAssessmentController(loaded: true, compatible: true, detail: "ready"),
            spacerController: MockMenuBarSpacerController(),
            eligibilityProvider: { .eligible },
            macOSMajorVersionProvider: { 27 },
            observeWorkspaceNotifications: false
        )
        try await plugin2.activate(context: makePluginContext(services: services))
        XCTAssertEqual(plugin2.currentPersistedState().deckDisplayMode, MenuBarDeckDisplayMode.compactStarGrid)
        let reloadedDeck = try unwrapMenuBarDeck(
            from: await plugin2.renderIslandWidget(
                widgetID: WeaveMenuBarPlugin.widgetID,
                size: .canvas2x2,
                mode: .live,
                isCompartment: true,
                fieldValues: [:]
            )
        )
        XCTAssertEqual(reloadedDeck.displayMode, JadeMenuBarDeckDisplayMode.compactStarGrid)

        // 4. Layout render smoke in `.compactStarGrid` with 26 apps (normal + Reduce Transparency/Motion).
        let deckView = JadeObsidianMenuBarDeckView(
            pluginID: WeaveMenuBarPlugin.pluginID,
            surfaceID: WeaveMenuBarPlugin.widgetID,
            model: reloadedDeck,
            viewportHeight: 206,
            showsBackdrop: true,
            resolveText: { $0 },
            onAction: { _ in }
        )
        let host = NSHostingView(rootView: deckView.frame(width: 520))
        host.frame = NSRect(x: 0, y: 0, width: 520, height: 320)
        host.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(host.fittingSize.height, 200)

        await plugin2.deactivate()
    }

    /// `TC-MB-302`: Hover & top-bar scroll reveal default OFF (zero active monitors),
    /// reject events over Island/notch/Mist/below-bar, and never accidentally wake `IslandStageHost` or Golden Weft.
    @MainActor
    func testPhase3HoverAndScrollRevealRespectsAntiAccidentalTriggerAndZeroIdleMonitors() async throws {
        // 1. Both gesture toggles default OFF in persisted state & settings schema.
        let initial = MenuBarPersistedState()
        XCTAssertFalse(initial.hoverRevealPopoverEnabled)
        XCTAssertFalse(initial.menuBarScrollRevealEnabled)

        @MainActor
        final class GestureRevealTestBox {
            var syncedConfigs: [(hover: Bool, scroll: Bool)] = []
            var weftRevealedCount = 0
            var hoverTriggeredCount = 0
            var scrollTriggeredCount = 0
            var mistSuppressed = false
        }
        let box = GestureRevealTestBox()
        let scanner = MockMenuBarScanner(trusted: true, items: [], runningBundleIDs: [])
        let plugin = WeaveMenuBarPlugin(
            hostActions: MenuBarPluginHostActions(
                onGestureRevealConfigChanged: { hover, scroll in
                    box.syncedConfigs.append((hover, scroll))
                }
            ),
            scanner: scanner,
            assessmentController: MockMenuBarAssessmentController(loaded: true, compatible: true, detail: "ready"),
            spacerController: MockMenuBarSpacerController(),
            eligibilityProvider: { .eligible },
            macOSMajorVersionProvider: { 27 },
            observeWorkspaceNotifications: false
        )
        try await plugin.activate(context: makePluginContext())
        XCTAssertEqual(box.syncedConfigs.last?.hover, false)
        XCTAssertEqual(box.syncedConfigs.last?.scroll, false)

        // 2. Verify IslandStageHost stays dormant and Weft is never woken during hover & scroll triggers.
        let islandHost = IslandStageHost(localize: { $0 }, onOpenHub: {}, onOpenSettings: {})
        islandHost.liveMonitoringEnabled = false
        islandHost.onWeftRevealRequested = { _, _ in
            box.weftRevealedCount += 1
        }
        XCTAssertEqual(islandHost.context.state, .dormant)

        let gestureController = MenuBarGestureRevealController(
            hoverDwellDuration: .milliseconds(25),
            scrollCooldown: 0.4,
            installLiveMonitors: false,
            isSuppressed: { box.mistSuppressed },
            onHoverRevealPopover: {
                islandHost.cancelPendingHoverWake()
                box.hoverTriggeredCount += 1
            },
            onScrollRevealTopBar: {
                islandHost.cancelPendingHoverWake()
                box.scrollTriggeredCount += 1
            }
        )

        // Default OFF -> zero monitors or overlays.
        XCTAssertFalse(gestureController.hasActiveHoverOverlay)
        XCTAssertFalse(gestureController.hasActiveScrollMonitors)

        // Hover enters & exits before dwell -> must NOT trigger.
        gestureController.updateConfiguration(hoverRevealPopover: true, scrollRevealTopBar: true, targetButton: nil)
        gestureController.handleHoverEntered()
        gestureController.handleHoverExited()
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(box.hoverTriggeredCount, 0, "Hover exit before dwell must cancel reveal")

        // Hover sustained past dwell -> triggers once while Island stays dormant and Weft stays untouched.
        gestureController.handleHoverEntered()
        try await Task.sleep(for: .milliseconds(60))
        XCTAssertEqual(box.hoverTriggeredCount, 1)
        XCTAssertEqual(islandHost.context.state, .dormant)
        XCTAssertEqual(box.weftRevealedCount, 0)

        // Mist Shield suppresses hover reveal.
        box.mistSuppressed = true
        gestureController.handleHoverEntered()
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(box.hoverTriggeredCount, 1, "Mist Shield must suppress hover reveal")
        box.mistSuppressed = false

        // 3. Top-bar scroll reveal anti-accidental-trigger geometry checks.
        let screenFrame = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let visibleFrame = CGRect(x: 0, y: 0, width: 1512, height: 945) // 37pt notch menu bar
        let islandRect = CGRect(x: 640, y: 945, width: 232, height: 37)

        // Inside Island/notch exclusion zone -> rejected.
        XCTAssertFalse(
            gestureController.handleScrollRevealCandidate(
                TopMenuBarScrollContext(
                    pointerLocation: CGPoint(x: 750, y: 965),
                    screenFrame: screenFrame,
                    visibleFrame: visibleFrame,
                    deltaX: 0,
                    deltaY: 12,
                    islandExclusionRect: islandRect
                ),
                now: Date(timeIntervalSince1970: 100)
            )
        )
        // Below menu bar -> rejected.
        XCTAssertFalse(
            gestureController.handleScrollRevealCandidate(
                TopMenuBarScrollContext(
                    pointerLocation: CGPoint(x: 1180, y: 900),
                    screenFrame: screenFrame,
                    visibleFrame: visibleFrame,
                    deltaX: 0,
                    deltaY: 12,
                    islandExclusionRect: islandRect
                ),
                now: Date(timeIntervalSince1970: 100)
            )
        )
        // Mist Shield / active overlay / momentum / tiny jitter -> rejected.
        XCTAssertFalse(
            gestureController.handleScrollRevealCandidate(
                TopMenuBarScrollContext(
                    pointerLocation: CGPoint(x: 1180, y: 965),
                    screenFrame: screenFrame,
                    visibleFrame: visibleFrame,
                    deltaX: 0,
                    deltaY: 12,
                    islandExclusionRect: islandRect,
                    isMistEnabled: true
                ),
                now: Date(timeIntervalSince1970: 100)
            )
        )
        XCTAssertFalse(
            gestureController.handleScrollRevealCandidate(
                TopMenuBarScrollContext(
                    pointerLocation: CGPoint(x: 1180, y: 965),
                    screenFrame: screenFrame,
                    visibleFrame: visibleFrame,
                    deltaX: 0,
                    deltaY: 12,
                    isMomentumPhase: true,
                    islandExclusionRect: islandRect
                ),
                now: Date(timeIntervalSince1970: 100)
            )
        )
        XCTAssertFalse(
            gestureController.handleScrollRevealCandidate(
                TopMenuBarScrollContext(
                    pointerLocation: CGPoint(x: 1180, y: 965),
                    screenFrame: screenFrame,
                    visibleFrame: visibleFrame,
                    deltaX: 0,
                    deltaY: 1.5,
                    islandExclusionRect: islandRect
                ),
                now: Date(timeIntervalSince1970: 100)
            )
        )

        // Blank right-hand menu bar area outside Island exclusion -> triggers cleanly!
        XCTAssertTrue(
            gestureController.handleScrollRevealCandidate(
                TopMenuBarScrollContext(
                    pointerLocation: CGPoint(x: 1180, y: 965),
                    screenFrame: screenFrame,
                    visibleFrame: visibleFrame,
                    deltaX: 0,
                    deltaY: -10,
                    islandExclusionRect: islandRect
                ),
                now: Date(timeIntervalSince1970: 100)
            )
        )
        XCTAssertEqual(box.scrollTriggeredCount, 1)
        XCTAssertEqual(islandHost.context.state, .dormant)
        XCTAssertEqual(box.weftRevealedCount, 0)

        // Cooldown suppresses immediate repeat within 0.4s, then allows after cooldown.
        XCTAssertFalse(
            gestureController.handleScrollRevealCandidate(
                TopMenuBarScrollContext(
                    pointerLocation: CGPoint(x: 1180, y: 965),
                    screenFrame: screenFrame,
                    visibleFrame: visibleFrame,
                    deltaX: 0,
                    deltaY: -10,
                    islandExclusionRect: islandRect
                ),
                now: Date(timeIntervalSince1970: 100.2)
            )
        )
        XCTAssertTrue(
            gestureController.handleScrollRevealCandidate(
                TopMenuBarScrollContext(
                    pointerLocation: CGPoint(x: 1180, y: 965),
                    screenFrame: screenFrame,
                    visibleFrame: visibleFrame,
                    deltaX: 0,
                    deltaY: -10,
                    islandExclusionRect: islandRect
                ),
                now: Date(timeIntervalSince1970: 100.6)
            )
        )
        XCTAssertEqual(box.scrollTriggeredCount, 2)

        // 4. Toggling switches ON then OFF via plugin syncs callbacks and leaves zero active monitors.
        await plugin.setHoverRevealPopoverEnabled(true, refreshHost: false)
        await plugin.setMenuBarScrollRevealEnabled(true, refreshHost: false)
        XCTAssertEqual(box.syncedConfigs.last?.hover, true)
        XCTAssertEqual(box.syncedConfigs.last?.scroll, true)

        await plugin.setHoverRevealPopoverEnabled(false, refreshHost: false)
        await plugin.setMenuBarScrollRevealEnabled(false, refreshHost: false)
        XCTAssertEqual(box.syncedConfigs.last?.hover, false)
        XCTAssertEqual(box.syncedConfigs.last?.scroll, false)

        gestureController.stop()
        XCTAssertFalse(gestureController.hasActiveHoverOverlay)
        XCTAssertFalse(gestureController.hasActiveScrollMonitors)

        await plugin.deactivate()
    }

    /// `TC-MB-303`: Status filtering (`all` / `running` / `collected`) never mutates hiding engine state;
    /// cleaning uninstalled apps removes only non-existent bundle IDs while preserving installed-but-not-running apps.
    @MainActor
    func testPhase3StatusFilterNonMutatingAndCleanupUninstalledPreservesInstalledHistory() async throws {
        let raycast = MenuBarItemEntry(
            id: "com.raycast.macos#0",
            bundleID: "com.raycast.macos",
            appName: "Raycast",
            itemTitle: "Raycast",
            pid: 4001,
            itemIndex: 0
        )
        let docker = MenuBarItemEntry(
            id: "com.docker.docker#0",
            bundleID: "com.docker.docker",
            appName: "Docker",
            itemTitle: "Docker",
            pid: 4002,
            itemIndex: 0
        )

        let dataDir = InMemoryPluginDataDirectoryBroker()
        let seeded = MenuBarPersistedState(
            hiddenBundleIDs: ["com.docker.docker", "com.linear.app", "com.ghost.uninstalled"],
            knownBundleIDs: [
                "com.raycast.macos",
                "com.docker.docker",
                "com.linear.app",
                "com.obsidian.md",
                "com.ghost.uninstalled",
                "com.old.alwaysgone",
            ],
            knownAppNames: [
                "com.raycast.macos": "Raycast",
                "com.docker.docker": "Docker",
                "com.linear.app": "Linear",
                "com.obsidian.md": "Obsidian",
                "com.ghost.uninstalled": "GhostApp",
                "com.old.alwaysgone": "OldGone",
            ],
            pinnedBundleIDs: ["com.docker.docker", "com.ghost.uninstalled"],
            systemBarHidingEnabled: true,
            alwaysHiddenBundleIDs: ["com.old.alwaysgone"],
            pinnedOrder: ["com.ghost.uninstalled", "com.docker.docker"],
            wideDisplayHiddenBundleIDs: ["com.ghost.uninstalled", "com.linear.app"],
            scenarioBindings: [
                "coding": MenuBarScenarioProfileBinding(
                    mode: .customSet,
                    customHiddenBundleIDs: ["com.ghost.uninstalled", "com.linear.app"]
                )
            ]
        )
        try await dataDir.writeFile(JSONEncoder().encode(seeded), relativePath: "menubar-state-v1.json")

        let installedSet: Set<String> = [
            "com.raycast.macos",
            "com.docker.docker",
            "com.linear.app",
            "com.obsidian.md",
        ]
        let scanner = MockMenuBarScanner(
            trusted: true,
            items: [raycast, docker],
            runningBundleIDs: ["com.raycast.macos", "com.docker.docker"]
        )
        let assessment = MockMenuBarAssessmentController(loaded: true, compatible: true, detail: "ready")
        let plugin = WeaveMenuBarPlugin(
            scanner: scanner,
            assessmentController: assessment,
            spacerController: MockMenuBarSpacerController(),
            eligibilityProvider: { .eligible },
            macOSMajorVersionProvider: { 27 },
            isAppInstalledProvider: { bundleID in installedSet.contains(bundleID) },
            observeWorkspaceNotifications: false
        )
        try await plugin.activate(context: makePluginContext(services: PluginContextServices(dataDirectory: dataDir)))

        // 1. Verify status filters partition cleanly WITHOUT changing hiding engine state.
        let resolutionBefore = plugin.currentEffectiveResolution()
        let stateBefore = plugin.currentPersistedState()
        let allowlistCallsBefore = assessment.appliedAllowlists.count

        let allApps = plugin.managedApps(filterMode: .all)
        let runningApps = plugin.managedApps(filterMode: .running)
        let collectedApps = plugin.managedApps(filterMode: .collected)

        XCTAssertEqual(Set(allApps.map(\.bundleID)), Set([
            "com.raycast.macos",
            "com.docker.docker",
            "com.linear.app",
            "com.obsidian.md",
            "com.ghost.uninstalled",
            "com.old.alwaysgone",
        ]))
        XCTAssertEqual(Set(runningApps.map(\.bundleID)), Set(["com.raycast.macos", "com.docker.docker"]))
        XCTAssertEqual(
            Set(collectedApps.map(\.bundleID)),
            Set(["com.docker.docker", "com.linear.app", "com.ghost.uninstalled", "com.old.alwaysgone"])
        )

        XCTAssertEqual(plugin.currentEffectiveResolution(), resolutionBefore, "Filtering must not alter hiding engine resolution")
        XCTAssertEqual(plugin.currentPersistedState(), stateBefore, "Filtering must not mutate persisted state")
        XCTAssertEqual(assessment.appliedAllowlists.count, allowlistCallsBefore, "Filtering must not trigger engine reconcile")

        // 2. Verify uninstalled count surfaced in declarative deck model.
        let deckBeforeCleanup = try unwrapMenuBarDeck(
            from: await plugin.renderIslandWidget(
                widgetID: WeaveMenuBarPlugin.widgetID,
                size: .canvas2x2,
                mode: .live,
                isCompartment: true,
                fieldValues: [:]
            )
        )
        XCTAssertEqual(deckBeforeCleanup.uninstalledCount, 2)

        // 3. One-click cleanup removes ONLY uninstalled apps and preserves installed-but-not-running apps.
        let rawAfterCleanupSnapshot = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: WeaveMenuBarPlugin.pluginID,
                surfaceID: WeaveMenuBarPlugin.widgetID,
                actionID: WeaveMenuBarPlugin.ActionID.cleanupUninstalled
            ),
            widgetID: WeaveMenuBarPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        let afterCleanupSnapshot = try XCTUnwrap(rawAfterCleanupSnapshot)
        let deckAfterCleanup = try unwrapMenuBarDeck(from: afterCleanupSnapshot)
        XCTAssertEqual(deckAfterCleanup.uninstalledCount, 0)

        let cleanedState = plugin.currentPersistedState()
        XCTAssertFalse(cleanedState.knownBundleIDs.contains("com.ghost.uninstalled"))
        XCTAssertFalse(cleanedState.knownBundleIDs.contains("com.old.alwaysgone"))
        XCTAssertFalse(cleanedState.hiddenBundleIDs.contains("com.ghost.uninstalled"))
        XCTAssertFalse(cleanedState.alwaysHiddenBundleIDs.contains("com.old.alwaysgone"))
        XCTAssertFalse(cleanedState.pinnedBundleIDs.contains("com.ghost.uninstalled"))
        XCTAssertFalse(cleanedState.pinnedOrder.contains("com.ghost.uninstalled"))
        XCTAssertNil(cleanedState.knownAppNames["com.ghost.uninstalled"])
        XCTAssertFalse(cleanedState.wideDisplayHiddenBundleIDs.contains("com.ghost.uninstalled"))
        XCTAssertFalse(cleanedState.scenarioBindings["coding"]?.customHiddenBundleIDs.contains("com.ghost.uninstalled") ?? false)

        // Installed-but-not-running apps MUST remain intact!
        XCTAssertTrue(cleanedState.knownBundleIDs.contains("com.linear.app"))
        XCTAssertTrue(cleanedState.hiddenBundleIDs.contains("com.linear.app"))
        XCTAssertTrue(cleanedState.knownBundleIDs.contains("com.obsidian.md"))
        XCTAssertEqual(cleanedState.knownAppNames["com.linear.app"], "Linear")
        XCTAssertEqual(cleanedState.knownAppNames["com.obsidian.md"], "Obsidian")
        XCTAssertTrue(cleanedState.wideDisplayHiddenBundleIDs.contains("com.linear.app"))
        XCTAssertTrue(cleanedState.scenarioBindings["coding"]?.customHiddenBundleIDs.contains("com.linear.app") ?? false)

        // Running apps remain intact.
        XCTAssertTrue(cleanedState.hiddenBundleIDs.contains("com.docker.docker"))
        XCTAssertTrue(cleanedState.pinnedBundleIDs.contains("com.docker.docker"))

        await plugin.deactivate()
    }

    func testPhase3PersistedStateBackwardCompatibilityAndRoundTrip() throws {
        let legacyJSON = """
        {
          "hiddenBundleIDs": ["com.raycast.macos"],
          "knownBundleIDs": ["com.raycast.macos"],
          "knownAppNames": {"com.raycast.macos": "Raycast"},
          "pinnedBundleIDs": [],
          "systemBarHidingEnabled": false,
          "autoHideNewApps": false,
          "enginePreference": "automatic"
        }
        """.data(using: .utf8)!

        let decoded = try JSONDecoder().decode(MenuBarPersistedState.self, from: legacyJSON)
        XCTAssertEqual(decoded.deckDisplayMode, .detailedList)
        XCTAssertFalse(decoded.hoverRevealPopoverEnabled)
        XCTAssertFalse(decoded.menuBarScrollRevealEnabled)

        var updated = decoded
        updated.deckDisplayMode = .compactStarGrid
        updated.hoverRevealPopoverEnabled = true
        updated.menuBarScrollRevealEnabled = true
        let roundTripped = try JSONDecoder().decode(MenuBarPersistedState.self, from: JSONEncoder().encode(updated))
        XCTAssertEqual(roundTripped, updated)
    }

    // MARK: - Phase 4: Local JSON Transfer (`MB-P4-01`) & Read-Only System Indicator Guide (`MB-P4-02`)

    /// `TC-MB-401`: Versioned JSON export/import round-trips three-tier groups, favorite order,
    /// display/scenario/Mist/battery/rehide policies & deck mode, strips `com.apple.*` & own bundle ID,
    /// NEVER escalates sensitive switches, and atomically rejects malformed or unsupported payloads.
    @MainActor
    func testPhase4JSONConfigExportImportValidationAndZeroEscalation() async throws {
        let sourceDir = InMemoryPluginDataDirectoryBroker()
        let sourceSeeded = MenuBarPersistedState(
            hiddenBundleIDs: ["com.docker.docker", "com.apple.controlcenter"],
            knownBundleIDs: ["com.docker.docker", "com.raycast.macos", "com.1password.1password"],
            knownAppNames: [
                "com.docker.docker": "Docker Desktop",
                "com.raycast.macos": "Raycast",
                "com.1password.1password": "1Password",
            ],
            pinnedBundleIDs: ["com.1password.1password", "com.docker.docker"],
            systemBarHidingEnabled: true,
            autoHideNewApps: true,
            enginePreference: .assessmentPreferred,
            alwaysHiddenBundleIDs: ["com.raycast.macos"],
            pinnedVisibleBundleIDs: ["com.1password.1password"],
            pinnedOrder: ["com.docker.docker", "com.1password.1password"],
            autoRehidePolicy: .onAppSwitch,
            wideDisplayPolicy: .customProfile,
            wideDisplayHiddenBundleIDs: ["com.docker.docker"],
            mistShieldPolicy: .hideAdditionalApps,
            mistShieldHiddenBundleIDs: ["com.1password.1password"],
            scenarioLinkageEnabled: false,
            scenarioBindings: [
                "coding": MenuBarScenarioProfileBinding(
                    mode: .customSet,
                    customHiddenBundleIDs: ["com.docker.docker", "com.raycast.macos"]
                )
            ],
            autoHidePolicy: .onNotchOverflow,
            batteryRevealEnabled: true,
            batteryVisibleBundleIDs: ["com.docker.docker"],
            deckDisplayMode: .compactStarGrid,
            hoverRevealPopoverEnabled: true,
            menuBarScrollRevealEnabled: true,
            showSystemIndicatorsGuide: true
        )
        try await sourceDir.writeFile(JSONEncoder().encode(sourceSeeded), relativePath: "menubar-state-v1.json")

        let sourcePlugin = WeaveMenuBarPlugin(
            scanner: MockMenuBarScanner(trusted: false),
            assessmentController: MockMenuBarAssessmentController(loaded: true, compatible: true, detail: "ready"),
            spacerController: MockMenuBarSpacerController(),
            eligibilityProvider: { .eligible },
            macOSMajorVersionProvider: { 27 },
            ownBundleID: "com.primordialweave.WeavePivot",
            observeWorkspaceNotifications: false
        )
        try await sourcePlugin.activate(context: makePluginContext(services: PluginContextServices(dataDirectory: sourceDir)))

        // 1. Export JSON and confirm schemaVersion + zero Apple/sensitive keys leaked.
        let exportedData = try await sourcePlugin.exportConfigurationJSONData()
        let exportedObject = try XCTUnwrap(JSONSerialization.jsonObject(with: exportedData) as? [String: Any])
        XCTAssertEqual(exportedObject["schemaVersion"] as? Int, MenuBarConfigurationSnapshot.currentSchemaVersion)
        XCTAssertNil(exportedObject["systemBarHidingEnabled"], "Export must not carry sensitive hiding escalation flag")
        XCTAssertNil(exportedObject["enginePreference"], "Export must not carry sensitive engine preference")
        XCTAssertNil(exportedObject["hoverRevealPopoverEnabled"], "Export must not carry hover escalation flag")
        XCTAssertNil(exportedObject["menuBarScrollRevealEnabled"], "Export must not carry scroll monitor escalation flag")

        // 2. Import into a fresh destination plugin with sensitive switches OFF; verify zero escalation!
        let destDir = InMemoryPluginDataDirectoryBroker()
        let destAssessment = MockMenuBarAssessmentController(loaded: true, compatible: true, detail: "ready")
        let destPlugin = WeaveMenuBarPlugin(
            scanner: MockMenuBarScanner(trusted: true, items: MockMenuBarScanner.sampleItems()),
            assessmentController: destAssessment,
            spacerController: MockMenuBarSpacerController(),
            eligibilityProvider: { .eligible },
            macOSMajorVersionProvider: { 27 },
            ownBundleID: "com.primordialweave.WeavePivot",
            observeWorkspaceNotifications: false
        )
        try await destPlugin.activate(context: makePluginContext(services: PluginContextServices(dataDirectory: destDir)))

        let report = try await destPlugin.importConfigurationJSONData(exportedData, refreshHost: false)
        XCTAssertEqual(report.schemaVersion, MenuBarConfigurationSnapshot.currentSchemaVersion)
        XCTAssertEqual(report.restoredTieredAppCount, 3)
        XCTAssertEqual(report.restoredPinnedCount, 2)
        XCTAssertEqual(report.filteredProtectedBundleCount, 0)

        let importedState = destPlugin.currentPersistedState()
        XCTAssertEqual(importedState.hiddenBundleIDs, ["com.docker.docker"])
        XCTAssertEqual(importedState.alwaysHiddenBundleIDs, ["com.raycast.macos"])
        XCTAssertEqual(importedState.pinnedVisibleBundleIDs, ["com.1password.1password"])
        XCTAssertEqual(importedState.pinnedOrder, ["com.docker.docker", "com.1password.1password"])
        XCTAssertEqual(importedState.autoRehidePolicy, .onAppSwitch)
        XCTAssertEqual(importedState.autoHidePolicy, .onNotchOverflow)
        XCTAssertEqual(importedState.wideDisplayPolicy, .customProfile)
        XCTAssertEqual(importedState.wideDisplayHiddenBundleIDs, ["com.docker.docker"])
        XCTAssertEqual(importedState.mistShieldPolicy, .hideAdditionalApps)
        XCTAssertEqual(importedState.mistShieldHiddenBundleIDs, ["com.1password.1password"])
        XCTAssertFalse(importedState.scenarioLinkageEnabled)
        XCTAssertEqual(
            importedState.scenarioBindings["coding"]?.customHiddenBundleIDs,
            ["com.docker.docker", "com.raycast.macos"]
        )
        XCTAssertTrue(importedState.batteryRevealEnabled)
        XCTAssertEqual(importedState.batteryVisibleBundleIDs, ["com.docker.docker"])
        XCTAssertEqual(importedState.deckDisplayMode, .compactStarGrid)

        // Sensitive switches MUST remain at destination's local defaults (zero permission escalation!).
        XCTAssertFalse(importedState.systemBarHidingEnabled)
        XCTAssertEqual(importedState.enginePreference, .automatic)
        XCTAssertFalse(importedState.hoverRevealPopoverEnabled)
        XCTAssertFalse(importedState.menuBarScrollRevealEnabled)
        XCTAssertFalse(importedState.showSystemIndicatorsGuide)

        // 3. Import a crafted JSON containing com.apple.* + ownBundleID + injected sensitive fields.
        let craftedJSON = """
        {
          "schemaVersion": 1,
          "hiddenBundleIDs": ["com.docker.docker", "com.apple.controlcenter", "com.primordialweave.WeavePivot"],
          "alwaysHiddenBundleIDs": ["com.apple.Spotlight", "com.raycast.macos"],
          "pinnedVisibleBundleIDs": ["com.apple.Clock"],
          "pinnedBundleIDs": ["com.docker.docker", "com.apple.controlcenter"],
          "pinnedOrder": ["com.apple.controlcenter", "com.docker.docker"],
          "autoHidePolicy": "always",
          "autoRehidePolicy": "after5Seconds",
          "wideDisplayPolicy": "followDefault",
          "wideDisplayHiddenBundleIDs": ["com.apple.Siri"],
          "mistShieldPolicy": "hideAllThirdParty",
          "mistShieldHiddenBundleIDs": ["com.apple.controlcenter"],
          "scenarioLinkageEnabled": true,
          "scenarioBindings": {
            "focus": {
              "mode": "customSet",
              "customHiddenBundleIDs": ["com.apple.TextInputMenuAgent", "com.docker.docker"]
            }
          },
          "batteryRevealEnabled": false,
          "batteryVisibleBundleIDs": ["com.apple.controlcenter"],
          "deckDisplayMode": "detailedList",
          "systemBarHidingEnabled": true,
          "enginePreference": "assessmentMode",
          "hoverRevealPopoverEnabled": true,
          "menuBarScrollRevealEnabled": true
        }
        """.data(using: .utf8)!

        let craftedReport = try await destPlugin.importConfigurationJSONData(craftedJSON, refreshHost: false)
        XCTAssertGreaterThanOrEqual(craftedReport.filteredProtectedBundleCount, 6)

        let sanitized = destPlugin.currentPersistedState()
        let allPersistedBundles = sanitized.hiddenBundleIDs
            .union(sanitized.alwaysHiddenBundleIDs)
            .union(sanitized.pinnedVisibleBundleIDs)
            .union(sanitized.pinnedBundleIDs)
            .union(sanitized.wideDisplayHiddenBundleIDs)
            .union(sanitized.mistShieldHiddenBundleIDs)
            .union(sanitized.batteryVisibleBundleIDs)
            .union(sanitized.scenarioBindings["focus"]?.customHiddenBundleIDs ?? [])
        XCTAssertTrue(allPersistedBundles.allSatisfy { !MenuBarAllowlist.isAppleProcess($0) })
        XCTAssertFalse(allPersistedBundles.contains("com.primordialweave.WeavePivot"))
        XCTAssertFalse(sanitized.systemBarHidingEnabled, "Injected systemBarHidingEnabled must be ignored")
        XCTAssertEqual(sanitized.enginePreference, .automatic, "Injected enginePreference must be ignored")
        XCTAssertFalse(sanitized.hoverRevealPopoverEnabled, "Injected hoverRevealPopoverEnabled must be ignored")
        XCTAssertFalse(sanitized.menuBarScrollRevealEnabled, "Injected menuBarScrollRevealEnabled must be ignored")

        // 4. Atomic rejection on malformed JSON, unsupported schemaVersion, illegal bundle ID, and oversized data.
        let snapshotBeforeErrors = destPlugin.currentPersistedState()

        let malformedPayloads: [Data] = [
            Data("{not-json".utf8),
            Data(#"{"schemaVersion":99,"hiddenBundleIDs":["com.docker.docker"]}"#.utf8),
            Data(#"{"schemaVersion":1,"hiddenBundleIDs":["../bad bundle id"]}"#.utf8),
            Data(repeating: 0x20, count: MenuBarConfigurationSnapshot.maxImportBytes + 1),
        ]
        for payload in malformedPayloads {
            do {
                _ = try await destPlugin.importConfigurationJSONData(payload, refreshHost: false)
                XCTFail("Expected invalid payload to throw MenuBarConfigTransferError")
            } catch is MenuBarConfigTransferError {
                // Expected typed rejection
            } catch {
                XCTFail("Unexpected error type: \(error)")
            }
            XCTAssertEqual(
                destPlugin.currentPersistedState(),
                snapshotBeforeErrors,
                "Failed import must leave existing state 100% untouched"
            )
        }

        await sourcePlugin.deactivate()
        await destPlugin.deactivate()
    }

    /// `TC-MB-402`: Optional read-only Apple system indicator guide defaults OFF, lists `com.apple.*`
    /// indicators read-only when enabled, exposes the public Control Center Settings URL, and NEVER
    /// writes any `com.apple.*` entry into hiding lists or Assessment Mode allowlists.
    @MainActor
    func testPhase4ReadOnlySystemIndicatorsGuideAndControlCenterURL() async throws {
        XCTAssertEqual(
            WeaveMenuBarPlugin.controlCenterSettingsURL.absoluteString,
            "x-apple.systempreferences:com.apple.ControlCenter-Settings.extension"
        )

        let fakeIndicators: [MenuBarSystemIndicatorEntry] = [
            MenuBarSystemIndicatorEntry(
                id: "com.apple.controlcenter#0",
                bundleID: "com.apple.controlcenter",
                displayName: "Wi-Fi",
                widthPoints: 26,
                isControlCenterManaged: true
            ),
            MenuBarSystemIndicatorEntry(
                id: "com.apple.Spotlight#0",
                bundleID: "com.apple.Spotlight",
                displayName: "Spotlight",
                widthPoints: 24,
                isControlCenterManaged: true
            ),
            // Stray non-Apple entry must be filtered out of the system indicators list.
            MenuBarSystemIndicatorEntry(
                id: "com.docker.docker#0",
                bundleID: "com.docker.docker",
                displayName: "Docker Desktop",
                widthPoints: 22,
                isControlCenterManaged: false
            ),
        ]

        let scanner = MockMenuBarScanner(
            trusted: true,
            items: MockMenuBarScanner.sampleItems(),
            systemIndicators: fakeIndicators
        )
        let assessment = MockMenuBarAssessmentController(loaded: true, compatible: true, detail: "ready")
        let plugin = WeaveMenuBarPlugin(
            scanner: scanner,
            assessmentController: assessment,
            spacerController: MockMenuBarSpacerController(),
            eligibilityProvider: { .eligible },
            macOSMajorVersionProvider: { 27 },
            observeWorkspaceNotifications: false
        )
        try await plugin.activate(
            context: makePluginContext(services: PluginContextServices(dataDirectory: InMemoryPluginDataDirectoryBroker()))
        )

        // 1. Default OFF: scan returns empty without leaking system items.
        XCTAssertFalse(plugin.currentPersistedState().showSystemIndicatorsGuide)
        let offScan = await plugin.scanReadOnlySystemIndicators()
        XCTAssertTrue(offScan.isEmpty)
        XCTAssertTrue(plugin.currentReadOnlySystemIndicators().isEmpty)

        // 2. Enable guide: read-only scan surfaces ONLY com.apple.* entries.
        await plugin.setShowSystemIndicatorsGuide(true, refreshHost: false)
        XCTAssertTrue(plugin.currentPersistedState().showSystemIndicatorsGuide)
        let indicators = plugin.currentReadOnlySystemIndicators()
        XCTAssertEqual(indicators.map(\.bundleID), ["com.apple.controlcenter", "com.apple.Spotlight"])
        XCTAssertEqual(indicators.map(\.widthPoints), [26, 24])

        // 3. Strictly read-only invariant: zero com.apple.* in persisted hiding sets, discoveredItems, or Assessment allowlist!
        let state = plugin.currentPersistedState()
        XCTAssertTrue(state.hiddenBundleIDs.allSatisfy { !MenuBarAllowlist.isAppleProcess($0) })
        XCTAssertTrue(state.alwaysHiddenBundleIDs.allSatisfy { !MenuBarAllowlist.isAppleProcess($0) })
        XCTAssertTrue(state.knownBundleIDs.allSatisfy { !MenuBarAllowlist.isAppleProcess($0) })
        XCTAssertTrue(plugin.currentDiscoveredItems().allSatisfy { !MenuBarAllowlist.isAppleProcess($0.bundleID) })

        await plugin.setAppTier(.collected, for: "com.docker.docker", refreshHost: false)
        await plugin.setSystemBarHidingEnabled(true, refreshHost: false)
        if let lastApplied = assessment.appliedAllowlists.last {
            XCTAssertFalse(lastApplied.contains("com.docker.docker"))
        }
        let resolution = plugin.currentEffectiveResolution()
        XCTAssertTrue(resolution.effectiveHiddenBundleIDs.allSatisfy { !MenuBarAllowlist.isAppleProcess($0) })

        // 4. Disabling guide clears the read-only cache immediately.
        await plugin.setShowSystemIndicatorsGuide(false, refreshHost: false)
        XCTAssertTrue(plugin.currentReadOnlySystemIndicators().isEmpty)

        let metrics = await plugin.diagnosticMetrics()
        XCTAssertEqual(metrics["showSystemIndicatorsGuide"], "false")
        XCTAssertEqual(metrics["readOnlySystemIndicatorCount"], "0")

        await plugin.deactivate()
    }

    // MARK: - First-Click Full Expansion & Standalone Popover Height Regressions

    /// Regression: standalone menu-bar popover must use the enlarged default height (`>= 360 pt` viewport)
    /// and dynamically resize the already-open `NSPanel` when async SwiftUI content grows after frame 0.
    @MainActor
    func testStandalonePopoverResizesOnAsyncContentGrowthAndUsesLargerDefaultHeight() async throws {
        XCTAssertGreaterThanOrEqual(JadeObsidianMenuBarDeckView.standalonePopoverViewportHeight, 360)
        XCTAssertGreaterThanOrEqual(JadeObsidianMenuBarDeckView.standalonePopoverPlaceholderHeight, 480)
        let expandedStarCapacity = JadeObsidianMenuBarDeckView.starGridFirstScreenCapacity(
            viewportWidth: 496,
            viewportHeight: JadeObsidianMenuBarDeckView.standalonePopoverViewportHeight
        )
        XCTAssertGreaterThanOrEqual(expandedStarCapacity, 60)

        struct AsyncGrowingPopoverContent: View {
            @State private var expanded = false

            var body: some View {
                Color.clear
                    .frame(width: 520, height: expanded ? 485 : 160)
                    .task {
                        try? await Task.sleep(for: .milliseconds(40))
                        expanded = true
                    }
            }
        }

        let statusBarHost = NSWindow(
            contentRect: NSRect(x: 800, y: 820, width: 28, height: 24),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        statusBarHost.isReleasedWhenClosed = false
        let anchorView = NSView(frame: NSRect(x: 0, y: 0, width: 28, height: 24))
        statusBarHost.contentView = anchorView
        statusBarHost.orderFrontRegardless()
        let token = UUID()

        defer {
            JadePopoverPresenter.shared.releaseCache(token: token)
            statusBarHost.orderOut(nil)
        }

        JadePopoverPresenter.shared.presentOrUpdate(
            token: token,
            from: anchorView,
            preferredEdge: .bottom,
            accentMaterial: .obsidianGold,
            colorSchemeOverride: .dark,
            surfacePalette: .obsidianGold,
            fromMenuBar: true,
            content: AsyncGrowingPopoverContent(),
            onDismiss: {}
        )

        let initialFrame = try XCTUnwrap(JadePopoverPresenter.shared.currentPanelFrame)
        XCTAssertLessThan(initialFrame.height, 300, "Initial frame starts at cold placeholder height before async load")

        try await Task.sleep(for: .milliseconds(250))

        let resizedFrame = try XCTUnwrap(JadePopoverPresenter.shared.currentPanelFrame)
        XCTAssertGreaterThanOrEqual(
            resizedFrame.height,
            485,
            "Open JadePopoverPresenter panel must expand cleanly once async content resolves"
        )
    }

    /// Regression: first click on 敛星's standalone Island compartment with a cold snapshot cache must NOT
    /// poison `measuredPluginCompartment` with the temporary loading placeholder height (~126 pt), and must
    /// expand to the full active `.menuBarDeck` height (~280+ pt) once the async snapshot lands.
    @MainActor
    func testFirstClickLianxingPluginCompartmentExpandsFullyWithoutLoadingPlaceholderPoisoning() async throws {
        let scanner = MockMenuBarScanner(trusted: true)
        let assessment = MockMenuBarAssessmentController(loaded: true, compatible: true, detail: "ready")
        let spacer = MockMenuBarSpacerController()
        let plugin = WeaveMenuBarPlugin(
            scanner: scanner,
            assessmentController: assessment,
            spacerController: spacer,
            eligibilityProvider: { .eligible },
            macOSMajorVersionProvider: { 27 },
            observeWorkspaceNotifications: false
        )
        try await plugin.activate(context: makePluginContext())
        defer { Task { await plugin.deactivate() } }

        let host = IslandStageHost(localize: { $0 }, onOpenHub: {}, onOpenSettings: {})
        host.onRenderIslandWidget = { pluginID, widgetID, size, _, isCompartment in
            guard pluginID == WeaveMenuBarPlugin.pluginID else { return nil }
            // Simulate cold async AX scan latency so the loading state renders first on frame 0.
            try? await Task.sleep(for: .milliseconds(80))
            return await plugin.renderIslandWidget(
                widgetID: widgetID,
                size: size,
                isCompartment: isCompartment,
                fieldValues: [:]
            )
        }
        host.updateRegisteredIslandWidgets(plugin.islandWidgets)
        var prefs = IslandPreferences.defaults
        prefs.widgetPlacements = [
            IslandWidgetPlacementConfig(
                widgetID: WeaveMenuBarPlugin.widgetID,
                pluginID: WeaveMenuBarPlugin.pluginID,
                enabled: true,
                size: .canvas2x2,
                showInHub: false,
                showAsCompartment: true
            )
        ]
        host.applyIslandPreferences(prefs)
        host.install(liveMonitoring: false)
        defer { host.shutDown() }

        host.selectCompartment(.hub)
        try await Task.sleep(for: .milliseconds(120))

        // First click onto 敛星 standalone compartment with cold cache (snapshot == nil initially).
        host.selectPluginCompartment(WeaveMenuBarPlugin.widgetID)
        try await Task.sleep(for: .milliseconds(35))

        // While loading, placeholder height (~126 pt) must never poison `measuredPluginCompartment`.
        if let loadingMeasured = host.measuredPluginCompartment,
           loadingMeasured.widgetID == WeaveMenuBarPlugin.widgetID {
            XCTAssertGreaterThanOrEqual(
                loadingMeasured.height,
                240,
                "Temporary loading placeholder must not record a shrunken height"
            )
        }

        // Wait for delayed snapshot + deferred DispatchQueue.main.async geometry writeback (bounded poll avoids CI/load timing flake).
        let deadline = ContinuousClock.now + .milliseconds(1500)
        while host.measuredPluginCompartment == nil && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(25))
        }

        XCTAssertEqual(host.context.state, .expanded)
        XCTAssertEqual(host.context.activePluginCompartmentID, WeaveMenuBarPlugin.widgetID)
        let cachedSnapshot = host.widgetSnapshot(widgetID: WeaveMenuBarPlugin.widgetID, isCompartment: true)
        XCTAssertNotNil(
            cachedSnapshot,
            "Snapshot should be cached after async render; keys=\(Array(host.islandWidgetSnapshots.keys))"
        )
        let measured = try XCTUnwrap(
            host.measuredPluginCompartment,
            "Active .menuBarDeck compartment should measure and expand to its full intrinsic height on first click (state=\(host.context.state), layout=\(host.layout.islandRect), panelVisible=\(host.panel?.isVisible ?? false), nodes=\(cachedSnapshot?.nodes.count ?? -1))"
        )
        XCTAssertEqual(measured.widgetID, WeaveMenuBarPlugin.widgetID)
        XCTAssertGreaterThanOrEqual(
            measured.height,
            265,
            "First-click 敛星 compartment must expand to full active deck height (~283 pt), not stay clipped at loading/252 pt"
        )
    }

    // MARK: - Helper

    private func unwrapMenuBarDeck(from snapshot: JadeDeclarativeViewSnapshot) throws -> JadeMenuBarDeckModel {
        guard let first = snapshot.nodes.first, case .menuBarDeck(_, let model) = first else {
            throw XCTSkip("Expected single .menuBarDeck node")
        }
        return model
    }

    private func flattenNodeIDs(_ nodes: [JadeDeclarativeNode]) -> Set<String> {
        var result: Set<String> = []
        for node in nodes {
            result.insert(node.id)
            switch node {
            case .vstack(_, _, let children), .hstack(_, _, let children):
                result.formUnion(flattenNodeIDs(children))
            case .section(_, _, let children):
                result.formUnion(flattenNodeIDs(children))
            case .card(_, _, _, _, let children):
                result.formUnion(flattenNodeIDs(children))
            case .grid(_, _, _, let children):
                result.formUnion(flattenNodeIDs(children))
            default:
                break
            }
        }
        return result
    }
}
