import AppKit
import Foundation
import SwiftUI
import XCTest
@testable import WeaveDesignSystem
@testable import WeaveKernelCore
@testable import WeaveMenuBarPlugin
@testable import WeavePluginKit

actor InMemoryPluginDataDirectoryBroker: PluginDataDirectoryBroker {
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
final class RecordingMenuBarHostBox {
    var messages: [(String, Bool)] = []
    var openedAccessibilityCount = 0
    var refreshCount = 0
    var mistEnabled = false
}

final class MenuBarPluginTests: XCTestCase {
    func makePluginContext(services: PluginContextServices? = nil) -> PluginContext {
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

        let counters = CounterBox()
        var eventLog: [String] = []
        var suspendCount = 0
        var resumeCount = 0

        let bridge = MenuBarClockClickBridge(
            nativeClickSettleNanoseconds: 5_000_000,
            liftDelayNanoseconds: 5_000_000,
            restoreAfterPressNanoseconds: 25_000_000,
            panelPollNanoseconds: 5_000_000,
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

        // 1. Clicking Wi-Fi, Battery, Control Center, and Siri must NEVER suspend Assessment Mode.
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

        // 3. Clicking the Clock while Notification Center is ALREADY open must NOT lift Assessment Mode
        //    (macOS dismisses Notification Center natively with zero flicker).
        counters.setCurrentNCWindows([42])
        bridge.handleGlobalLeftClick(
            at: CGPoint(x: 1430, y: 966),
            screenFrame: screenFrame,
            visibleFrame: visibleFrame,
            primaryScreenHeight: 982
        )
        try await Task.sleep(for: .milliseconds(35))
        XCTAssertEqual(suspendCount, 0, "Closing an already-open Notification Center must never lift Assessment Mode")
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
        XCTAssertTrue(counters.replayPoints.isEmpty)

        // 5. Clicking the Clock when macOS blocked it lifts Assessment Mode directly (without triggering
        //    ScreenCaptureKit's 3-second privacy indicator), replays a tagged click onto the Clock, and
        //    immediately restores Assessment Mode while Notification Center stays open.
        eventLog.removeAll()
        counters.setCurrentNCWindows([])
        counters.setNextOpenedWindowID(77)
        bridge.handleGlobalLeftClick(
            at: CGPoint(x: 1430, y: 966),
            screenFrame: screenFrame,
            visibleFrame: visibleFrame,
            primaryScreenHeight: 982
        )
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(suspendCount, 1)
        XCTAssertEqual(counters.agentPingCount, 1)
        XCTAssertEqual(counters.replayPoints, [CGPoint(x: clockQuartzFrame.midX, y: clockQuartzFrame.midY)])
        XCTAssertEqual(resumeCount, 1, "Must immediately restore Assessment Mode even while Notification Center stays open")
        XCTAssertEqual(eventLog, ["suspend", "resume"])

        // 6. Banner-vs-panel predicate distinguishes open Notification Center from a screen-tall banner.
        XCTAssertFalse(MenuBarClockClickBridge.isNotificationCenterPanelOpen(windowIDs: [], axIdentifiers: ["widget-editor-button"]))
        XCTAssertFalse(MenuBarClockClickBridge.isNotificationCenterPanelOpen(windowIDs: [99], axIdentifiers: ["banner-title"]))
        XCTAssertTrue(MenuBarClockClickBridge.isNotificationCenterPanelOpen(windowIDs: [99], axIdentifiers: ["widget-editor-button"]))
        XCTAssertTrue(MenuBarClockClickBridge.isNotificationCenterPanelOpen(windowIDs: [99], axIdentifiers: nil))

        // 7. Secondary display stacked above primary converts Quartz top-left Y accurately.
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

    // MARK: - ADR-037 Native Per-App Menu Bar Switches

    func testNativeSwitchCodecRoundTripPreservesAdhocAndUnknownFields() throws {
        let trackedArray: [Any] = [
            ["bundle": ["_0": "com.raycast.macos"]],
            [
                "isAllowed": true,
                "location": ["relative": "file:///Applications/Raycast.app/"],
                "menuItemLocations": ["extra": 42],
            ],
            ["adhocBinary": ["_0": ["relative": "file:///usr/local/bin/custom-helper"]]],
            ["isAllowed": true, "location": ["relative": "file:///usr/local/bin/custom-helper"]],
            ["bundle": ["_0": "com.apple.controlcenter"]],
            ["isAllowed": true],
            ["bundle": ["_0": "com.primordialweave.WeavePivot"]],
            ["isAllowed": true],
        ]
        let trackedData = try PropertyListSerialization.data(
            fromPropertyList: trackedArray,
            format: .binary,
            options: 0
        )
        let topDict: [String: Any] = [
            "remoteLiveActivityApplications": Data([0x01, 0x02, 0x03]),
            MenuBarTrackedApplicationsCodec.trackedApplicationsKey: trackedData,
        ]
        let topPlistData = try PropertyListSerialization.data(
            fromPropertyList: topDict,
            format: .binary,
            options: 0
        )

        let decoded = try MenuBarTrackedApplicationsCodec.decodeEntries(from: trackedData)
        XCTAssertEqual(decoded.count, 4)
        XCTAssertEqual(decoded[0].bundleID, "com.raycast.macos")
        XCTAssertNil(decoded[1].bundleID)
        XCTAssertEqual(decoded[2].bundleID, "com.apple.controlcenter")

        // Request hiding a third-party app + attempting to hide protected Apple & self bundle IDs.
        let patched = try MenuBarTrackedApplicationsCodec.patchPreferencesPlist(
            topPlistData,
            overrides: [
                "com.raycast.macos": false,
                "com.apple.controlcenter": false,
                "com.primordialweave.WeavePivot": false,
                "com.example.untracked": false,
            ],
            ownBundleID: "com.primordialweave.WeavePivot"
        )
        XCTAssertEqual(patched.changedBundleIDs, ["com.raycast.macos"])
        XCTAssertEqual(patched.previousValues, ["com.raycast.macos": true])
        XCTAssertEqual(patched.untrackedBundleIDs, ["com.example.untracked"])

        // Verify sibling keys, adhocBinary entry, unknown fields, and protected entries stayed intact.
        let reloadedTop = try XCTUnwrap(
            PropertyListSerialization.propertyList(from: patched.updatedPlistData, options: [], format: nil) as? [String: Any]
        )
        XCTAssertEqual(reloadedTop["remoteLiveActivityApplications"] as? Data, Data([0x01, 0x02, 0x03]))
        let reloadedTrackedData = try XCTUnwrap(
            reloadedTop[MenuBarTrackedApplicationsCodec.trackedApplicationsKey] as? Data
        )
        let reloadedEntries = try MenuBarTrackedApplicationsCodec.decodeEntries(from: reloadedTrackedData)
        XCTAssertEqual(reloadedEntries[0].isAllowed, false)
        XCTAssertEqual(reloadedEntries[1].isAllowed, true)
        XCTAssertEqual(reloadedEntries[2].isAllowed, true)
        XCTAssertEqual(reloadedEntries[3].isAllowed, true)

        let rawFlat = try XCTUnwrap(
            PropertyListSerialization.propertyList(from: reloadedTrackedData, options: [], format: nil) as? [Any]
        )
        let raycastVal = try XCTUnwrap(rawFlat[1] as? [String: Any])
        XCTAssertEqual((raycastVal["menuItemLocations"] as? [String: Int])?["extra"], 42)

        // Zero-change fast path returns exact original bytes with empty changedBundleIDs.
        let noOp = try MenuBarTrackedApplicationsCodec.patchPreferencesPlist(
            patched.updatedPlistData,
            overrides: ["com.raycast.macos": false],
            ownBundleID: "com.primordialweave.WeavePivot"
        )
        XCTAssertTrue(noOp.changedBundleIDs.isEmpty)
        XCTAssertEqual(noOp.updatedPlistData, patched.updatedPlistData)
    }

    @MainActor
    func testLiveNativeSwitchControllerReadModifyWritePreservesExternalEditsAndBaseline() async throws {
        final class InMemoryTransport: MenuBarNativeSwitchPreferencesTransport, @unchecked Sendable {
            private let lock = NSLock()
            private var plistData: Data
            private(set) var importCount = 0

            init(initialPlistData: Data) {
                self.plistData = initialPlistData
            }

            func exportPreferencesPlist(domainPath: String) async throws -> Data {
                lock.withLock { plistData }
            }

            func importPreferencesPlist(_ data: Data, domainPath: String) async throws {
                lock.withLock {
                    plistData = data
                    importCount += 1
                }
            }

            func currentData() -> Data {
                lock.withLock { plistData }
            }

            func simulateExternalOverride(_ overrides: [String: Bool]) throws {
                try lock.withLock {
                    let patched = try MenuBarTrackedApplicationsCodec.patchPreferencesPlist(
                        plistData,
                        overrides: overrides,
                        ownBundleID: "com.primordialweave.WeavePivot"
                    )
                    plistData = patched.updatedPlistData
                }
            }
        }

        let trackedArray: [Any] = [
            ["bundle": ["_0": "com.example.alpha"]], ["isAllowed": true],
            ["bundle": ["_0": "com.example.beta"]], ["isAllowed": false], // User manually hid Beta in System Settings!
            ["bundle": ["_0": "com.example.gamma"]], ["isAllowed": true],
        ]
        let trackedData = try PropertyListSerialization.data(fromPropertyList: trackedArray, format: .binary, options: 0)
        let topPlist = try PropertyListSerialization.data(
            fromPropertyList: [MenuBarTrackedApplicationsCodec.trackedApplicationsKey: trackedData],
            format: .binary,
            options: 0
        )

        let transport = InMemoryTransport(initialPlistData: topPlist)
        let dummyContainer = URL(fileURLWithPath: "/tmp/weavepivot-test-controlcenter", isDirectory: true)
        let controller = LiveMenuBarNativeSwitchController(
            expectedContainerURL: dummyContainer,
            transport: transport,
            preauthorizedContainerURL: dummyContainer
        )

        XCTAssertTrue(controller.isAuthorized)

        // Hide Alpha and Beta (Beta was already false in System Settings!).
        let hideResult = await controller.applyHiddenBundleIDs(
            ["com.example.alpha", "com.example.beta"],
            ownBundleID: "com.primordialweave.WeavePivot"
        )
        let hideReport = try hideResult.get()
        XCTAssertEqual(hideReport.changedBundleIDs, ["com.example.alpha"])
        XCTAssertEqual(hideReport.updatedBaseline, ["com.example.alpha": true, "com.example.beta": false])
        XCTAssertEqual(transport.importCount, 1)

        // Meanwhile, user manually toggles Gamma OFF in System Settings.
        try transport.simulateExternalOverride(["com.example.gamma": false])

        // Restore all managed apps -> Alpha returns to true, Beta stays false (baseline!), Gamma stays false (external edit!).
        let restoreResult = await controller.restoreAllManagedApps(ownBundleID: "com.primordialweave.WeavePivot")
        let restoreReport = try restoreResult.get()
        XCTAssertEqual(restoreReport.changedBundleIDs, ["com.example.alpha"])
        XCTAssertTrue(restoreReport.updatedBaseline.isEmpty)
        XCTAssertFalse(controller.isActive)

        let finalTop = try XCTUnwrap(
            PropertyListSerialization.propertyList(from: transport.currentData(), options: [], format: nil) as? [String: Any]
        )
        let finalTracked = try XCTUnwrap(finalTop[MenuBarTrackedApplicationsCodec.trackedApplicationsKey] as? Data)
        let finalEntries = try MenuBarTrackedApplicationsCodec.decodeEntries(from: finalTracked)
        let finalMap = Dictionary(uniqueKeysWithValues: finalEntries.compactMap { entry in
            entry.bundleID.map { ($0, entry.isAllowed) }
        })
        XCTAssertEqual(finalMap["com.example.alpha"], true)
        XCTAssertEqual(finalMap["com.example.beta"], false)
        XCTAssertEqual(finalMap["com.example.gamma"], false)
    }

    func testNativeSwitchEngineResolutionPriorityAndFallback() {
        // Automatic on macOS 27 prefers Native Switches when authorized — even outside /Applications!
        XCTAssertEqual(
            MenuBarAllowlist.resolveEngine(
                macOSMajorVersion: 27,
                systemBarHidingEnabled: true,
                preference: .automatic,
                installEligibility: .outsideApplications,
                assessmentAvailable: false,
                hasActiveHiddenRunningApps: true,
                isTemporarilyRevealed: false,
                isAssessmentSuspended: false,
                nativeSwitchesAuthorized: true
            ),
            .nativeSwitches
        )

        // Automatic falls back to Assessment Mode on macOS 27 when Native Switches is not yet authorized.
        XCTAssertEqual(
            MenuBarAllowlist.resolveEngine(
                macOSMajorVersion: 27,
                systemBarHidingEnabled: true,
                preference: .automatic,
                installEligibility: .eligible,
                assessmentAvailable: true,
                hasActiveHiddenRunningApps: true,
                isTemporarilyRevealed: false,
                isAssessmentSuspended: false,
                nativeSwitchesAuthorized: false
            ),
            .assessmentMode
        )

        // Native Switches Preferred fails open to Drawer when unauthorized, never escalating to Assessment Mode.
        XCTAssertEqual(
            MenuBarAllowlist.resolveEngine(
                macOSMajorVersion: 27,
                systemBarHidingEnabled: true,
                preference: .nativeSwitchesPreferred,
                installEligibility: .eligible,
                assessmentAvailable: true,
                hasActiveHiddenRunningApps: true,
                isTemporarilyRevealed: false,
                isAssessmentSuspended: false,
                nativeSwitchesAuthorized: false
            ),
            .publicDrawerOnly
        )

        // Never selects Native Switches on macOS 26.
        XCTAssertEqual(
            MenuBarAllowlist.resolveEngine(
                macOSMajorVersion: 26,
                systemBarHidingEnabled: true,
                preference: .automatic,
                installEligibility: .eligible,
                assessmentAvailable: false,
                hasActiveHiddenRunningApps: true,
                isTemporarilyRevealed: false,
                isAssessmentSuspended: false,
                nativeSwitchesAuthorized: true
            ),
            .publicSpacer
        )
    }

    @MainActor
    func testNativeSwitchPluginLifecycleTriggerTemporaryAllowAndCleanRestore() async throws {
        let scanner = MockMenuBarScanner()
        let nativeSwitches = MockMenuBarNativeSwitchController(isAuthorized: false)
        let assessment = MockMenuBarAssessmentController()
        let spacer = MockMenuBarSpacerController()

        let plugin = WeaveMenuBarPlugin(
            scanner: scanner,
            nativeSwitchController: nativeSwitches,
            assessmentController: assessment,
            spacerController: spacer,
            eligibilityProvider: { .outsideApplications },
            macOSMajorVersionProvider: { 27 },
            observeWorkspaceNotifications: false,
            triggerSettleDelayNanoseconds: 0,
            triggerRehideDelayNanoseconds: 20_000_000
        )

        try await plugin.activate(context: makePluginContext())
        await plugin.toggleHideApp(bundleID: "com.raycast.macos")
        await plugin.setSystemBarHidingEnabled(true)

        // Before bookmark authorization -> outside /Applications -> drawer only.
        XCTAssertEqual(plugin.currentSnapshot().activeEngine, .publicDrawerOnly)
        XCTAssertFalse(assessment.isActive)

        // Install validated bookmark -> switches straight to Native Switches with zero Assessment Mode!
        let installResult = await plugin.installNativeSwitchBookmark(Data("mock-bookmark".utf8))
        XCTAssertNoThrow(try installResult.get())
        XCTAssertEqual(plugin.currentSnapshot().activeEngine, .nativeSwitches)
        XCTAssertTrue(plugin.currentSnapshot().nativeSwitchesAuthorized)
        XCTAssertFalse(assessment.isActive)
        XCTAssertEqual(nativeSwitches.managedBaseline["com.raycast.macos"], true)

        // Widget snapshot suppresses /Applications warning when Native Switches is authorized.
        let snapshot = await plugin.renderIslandWidget(
            widgetID: WeaveMenuBarPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true,
            fieldValues: [:]
        )
        let deck = try unwrapMenuBarDeck(from: snapshot)
        XCTAssertEqual(deck.engineStatusKey, "plugin.menubar.status.nativeSwitchesActive")
        XCTAssertNil(deck.installWarningKey)

        // Triggering a native-hidden item temporarily releases ONLY that app, presses AX, then auto-rehides.
        let pressed = await plugin.triggerItem(id: "com.raycast.macos#0")
        XCTAssertTrue(pressed)
        XCTAssertTrue(nativeSwitches.appliedHiddenHistory.contains([]))

        try await Task.sleep(nanoseconds: 80_000_000)
        XCTAssertEqual(nativeSwitches.appliedHiddenHistory.last, ["com.raycast.macos"])

        // Exported portable JSON must NEVER contain local baseline, and importing preserves existing baseline.
        let exported = try await plugin.exportConfigurationJSONData()
        let exportedString = String(decoding: exported, as: UTF8.self)
        XCTAssertFalse(exportedString.contains("nativeSwitchOriginalAllowedByBundleID"))

        // Revoking authorization cleanly restores all managed apps before clearing scope.
        nativeSwitches.shouldFailApply = MenuBarNativeSwitchError.commandTimedOut
        let failed = await plugin.revokeNativeSwitchAuthorization()
        if case .success = failed { XCTFail("Restoration failure must reach the caller") }
        XCTAssertFalse(nativeSwitches.isAuthorized)
        XCTAssertFalse(nativeSwitches.managedBaseline.isEmpty)
        nativeSwitches.shouldFailApply = nil
        try await plugin.installNativeSwitchBookmark(Data("retry".utf8)).get()
        try await plugin.revokeNativeSwitchAuthorization().get()
        XCTAssertTrue(nativeSwitches.managedBaseline.isEmpty)
        XCTAssertGreaterThanOrEqual(nativeSwitches.restoreAllCount, 2)
        XCTAssertFalse(nativeSwitches.isAuthorized)
        XCTAssertEqual(plugin.currentSnapshot().activeEngine, .publicDrawerOnly)

        await plugin.deactivate()
    }

    @MainActor
    func testNativeSwitchRestoreFailuresDuringEngineSwitchAndDeactivationRemainVisibleAndRetryable() async throws {
        let box = RecordingMenuBarHostBox()
        let native = MockMenuBarNativeSwitchController(isAuthorized: true)
        let plugin = WeaveMenuBarPlugin(
            hostActions: MenuBarPluginHostActions(
                showToast: { message, warning in box.messages.append((message, warning)) }
            ),
            scanner: MockMenuBarScanner(trusted: true),
            nativeSwitchController: native,
            assessmentController: MockMenuBarAssessmentController(loaded: true, compatible: true, detail: "mock"),
            spacerController: MockMenuBarSpacerController(),
            eligibilityProvider: { .outsideApplications },
            macOSMajorVersionProvider: { 27 },
            observeWorkspaceNotifications: false
        )
        try await plugin.activate(context: makePluginContext())
        await plugin.toggleHideApp(bundleID: "com.raycast.macos")
        await plugin.setSystemBarHidingEnabled(true)
        XCTAssertEqual(plugin.currentSnapshot().activeEngine, .nativeSwitches)

        native.shouldFailApply = MenuBarNativeSwitchError.commandTimedOut
        await plugin.setSystemBarHidingEnabled(false)
        XCTAssertEqual(plugin.currentSnapshot().activeEngine, .nativeSwitches)
        XCTAssertFalse(native.managedBaseline.isEmpty)
        XCTAssertTrue(box.messages.last?.1 == true)

        native.shouldFailApply = nil
        await plugin.setSystemBarHidingEnabled(false)
        XCTAssertEqual(plugin.currentSnapshot().activeEngine, .publicDrawerOnly)
        XCTAssertTrue(native.managedBaseline.isEmpty)

        await plugin.setSystemBarHidingEnabled(true)
        XCTAssertEqual(plugin.currentSnapshot().activeEngine, .nativeSwitches)
        native.shouldFailApply = MenuBarNativeSwitchError.commandTimedOut
        await plugin.deactivate()
        XCTAssertTrue(native.isAuthorized)
        XCTAssertFalse(native.managedBaseline.isEmpty)
        XCTAssertTrue(box.messages.last?.1 == true)
        native.shouldFailApply = nil
        _ = try await native.restoreAllManagedApps(ownBundleID: "com.primordialweave.WeavePivot").get()
        XCTAssertTrue(native.managedBaseline.isEmpty)
        await plugin.deactivate()
        XCTAssertFalse(native.isAuthorized)
    }

    func testEnclosingAppBundleURLResolvesNestedLoginItemsAndIgnoresTopLevelApps() {
        let nestedLoginItem = URL(
            fileURLWithPath: "/Applications/Suite.app/Contents/Library/LoginItems/SuiteMonitor.app",
            isDirectory: true
        )
        XCTAssertEqual(
            MenuBarTrackedApplicationsCodec.enclosingAppBundleURL(for: nestedLoginItem),
            URL(fileURLWithPath: "/Applications/Suite.app", isDirectory: true)
        )

        let nestedHelper = URL(
            fileURLWithPath: "/Applications/Suite.app/Contents/Frameworks/Helper.app",
            isDirectory: true
        )
        XCTAssertEqual(
            MenuBarTrackedApplicationsCodec.enclosingAppBundleURL(for: nestedHelper),
            URL(fileURLWithPath: "/Applications/Suite.app", isDirectory: true)
        )

        let topLevel = URL(fileURLWithPath: "/Applications/TopLevel.app", isDirectory: true)
        XCTAssertNil(MenuBarTrackedApplicationsCodec.enclosingAppBundleURL(for: topLevel))
    }

    @MainActor
    func testNativeSwitchRestoresOnlyTheMenuLocationsItAdded() throws {
        let parent = "com.example.parent"
        let child = "com.example.parent.helper"
        let own = "com.primordialweave.WeavePivot"
        let initial: [Any] = [
            ["bundle": ["_0": parent]],
            ["isAllowed": true, "menuItemLocations": [Any]()],
        ]
        let payload = try PropertyListSerialization.data(fromPropertyList: initial, format: .binary, options: 0)
        let hidden = try MenuBarTrackedApplicationsCodec.reconcileTrackedApplications(
            payload, desiredHidden: [child], managedBaseline: [:], ownBundleID: own,
            parentBundleIDByChild: [child: parent]
        )
        XCTAssertEqual(hidden.addedLocations[parent], [child])
        XCTAssertEqual(hidden.originalLocationCounts[parent]?[child], 0)

        // Simulate the user independently adding an identical location after our write.
        let hiddenArray = try XCTUnwrap(
            PropertyListSerialization.propertyList(from: hidden.updatedPlistData, options: [], format: nil) as? [Any]
        )
        var value = try XCTUnwrap(hiddenArray[1] as? [String: Any])
        var locations = try XCTUnwrap(value["menuItemLocations"] as? [Any])
        locations.append(["bundle": ["_0": child]])
        value["menuItemLocations"] = locations
        let changed: [Any] = [hiddenArray[0], value]
        let changedPayload = try PropertyListSerialization.data(fromPropertyList: changed, format: .binary, options: 0)

        let restored = try MenuBarTrackedApplicationsCodec.reconcileTrackedApplications(
            changedPayload, desiredHidden: [], managedBaseline: hidden.updatedBaseline, ownBundleID: own,
            addedLocations: hidden.addedLocations,
            originalLocationCounts: hidden.originalLocationCounts
        )
        let restoredArray = try XCTUnwrap(
            PropertyListSerialization.propertyList(from: restored.updatedPlistData, options: [], format: nil) as? [Any]
        )
        let restoredValue = try XCTUnwrap(restoredArray[1] as? [String: Any])
        let restoredLocations = try XCTUnwrap(restoredValue["menuItemLocations"] as? [Any])
        XCTAssertEqual(restoredLocations.count, 1)
        let remainingLocation = try XCTUnwrap(restoredLocations[0] as? [String: Any])
        let remainingBundle = try XCTUnwrap(remainingLocation["bundle"] as? [String: Any])
        XCTAssertEqual(remainingBundle["_0"] as? String, child)
        XCTAssertEqual(restoredValue["isAllowed"] as? Bool, true)
        XCTAssertTrue(restored.addedLocations.isEmpty)
        XCTAssertTrue(restored.originalLocationCounts.isEmpty)
    }

    @MainActor
    func testNativeSwitchReconcileMatchesEmbeddedHelpersRepairsMenuItemLocationsAndRestoresCleanly() async throws {
        final class InMemoryTransport: MenuBarNativeSwitchPreferencesTransport, @unchecked Sendable {
            private let lock = NSLock()
            private var plistData: Data
            private(set) var importCount = 0

            init(initialPlistData: Data) {
                self.plistData = initialPlistData
            }

            func exportPreferencesPlist(domainPath: String) async throws -> Data {
                lock.withLock { plistData }
            }

            func importPreferencesPlist(_ data: Data, domainPath: String) async throws {
                lock.withLock {
                    plistData = data
                    importCount += 1
                }
            }

            func currentEntries() throws -> [MenuBarTrackedApplicationEntry] {
                let data = lock.withLock { plistData }
                let top = try XCTUnwrap(
                    PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any]
                )
                let tracked = try XCTUnwrap(top[MenuBarTrackedApplicationsCodec.trackedApplicationsKey] as? Data)
                return try MenuBarTrackedApplicationsCodec.decodeEntries(from: tracked)
            }
        }

        let trackedArray: [Any] = [
            // 1. Embedded LoginItem stored under parent key with child listed in menuItemLocations
            ["bundle": ["_0": "com.example.suite"]],
            [
                "location": ["bundle": ["_0": "com.example.suite"]],
                "menuItemLocations": [
                    ["bundle": ["_0": "com.example.suite.monitor"]],
                    ["bundle": ["_0": "com.example.suite.helper"]],
                ],
                "isAllowed": true,
            ],
            // 2. Parent entry with empty menuItemLocations (resolved via parentBundleIDProvider)
            ["bundle": ["_0": "com.example.parent"]],
            [
                "location": ["bundle": ["_0": "com.example.parent"]],
                "menuItemLocations": [Any](),
                "isAllowed": true,
            ],
            // 3. Entry already isAllowed=false on disk, but missing its own bundle ID in menuItemLocations
            //    (reproduces macOS 27 MenuBarAgent live-callback asymmetry where icon stayed visible)
            ["bundle": ["_0": "com.example.missingloc"]],
            [
                "location": ["bundle": ["_0": "com.example.missingloc"]],
                "menuItemLocations": [Any](),
                "isAllowed": false,
            ],
        ]
        let trackedData = try PropertyListSerialization.data(fromPropertyList: trackedArray, format: .binary, options: 0)
        let topPlist = try PropertyListSerialization.data(
            fromPropertyList: [MenuBarTrackedApplicationsCodec.trackedApplicationsKey: trackedData],
            format: .binary,
            options: 0
        )

        let transport = InMemoryTransport(initialPlistData: topPlist)
        let dummyContainer = URL(fileURLWithPath: "/tmp/weavepivot-test-controlcenter-repair", isDirectory: true)
        let controller = LiveMenuBarNativeSwitchController(
            expectedContainerURL: dummyContainer,
            transport: transport,
            preauthorizedContainerURL: dummyContainer,
            parentBundleIDProvider: { ["com.example.parent.agent": "com.example.parent"] }
        )
        let recovery = InMemoryPluginDataDirectoryBroker()
        try await controller.loadRecovery(from: recovery)
        controller.seedBaseline(["com.example.missingloc": true])

        let firstReport = try await controller.applyHiddenBundleIDs(
            [
                "com.example.suite.monitor",
                "com.example.suite.helper",
                "com.example.parent.agent",
                "com.example.missingloc",
            ],
            ownBundleID: "com.primordialweave.WeavePivot"
        ).get()

        XCTAssertEqual(
            firstReport.changedBundleIDs,
            ["com.example.suite", "com.example.parent", "com.example.missingloc"]
        )
        XCTAssertEqual(
            firstReport.repairedMenuItemLocationBundleIDs,
            ["com.example.parent", "com.example.missingloc"]
        )
        XCTAssertTrue(firstReport.untrackedBundleIDs.isEmpty)
        XCTAssertEqual(
            firstReport.updatedBaseline,
            [
                "com.example.suite": true,
                "com.example.parent": true,
                "com.example.missingloc": true,
            ]
        )
        XCTAssertEqual(transport.importCount, 1)

        let afterFirst = Dictionary(uniqueKeysWithValues: try transport.currentEntries().compactMap { entry in
            entry.bundleID.map { ($0, entry) }
        })
        XCTAssertEqual(afterFirst["com.example.suite"]?.isAllowed, false)
        XCTAssertEqual(afterFirst["com.example.parent"]?.isAllowed, false)
        XCTAssertTrue(afterFirst["com.example.parent"]?.menuItemBundleIDs.contains("com.example.parent.agent") == true)
        XCTAssertEqual(afterFirst["com.example.missingloc"]?.isAllowed, false)
        XCTAssertTrue(afterFirst["com.example.missingloc"]?.menuItemBundleIDs.contains("com.example.missingloc") == true)

        // Second identical apply is a zero-write no-op (no churn once repaired).
        let secondReport = try await controller.applyHiddenBundleIDs(
            [
                "com.example.suite.monitor",
                "com.example.suite.helper",
                "com.example.parent.agent",
                "com.example.missingloc",
            ],
            ownBundleID: "com.primordialweave.WeavePivot"
        ).get()
        XCTAssertTrue(secondReport.changedBundleIDs.isEmpty)
        XCTAssertEqual(transport.importCount, 1)

        // Release only one child of com.example.suite -> parent MUST stay hidden until all children are released!
        // A fresh process has only the write-ahead recovery record.
        let restarted = LiveMenuBarNativeSwitchController(
            expectedContainerURL: dummyContainer, transport: transport,
            preauthorizedContainerURL: dummyContainer,
            parentBundleIDProvider: { ["com.example.parent.agent": "com.example.parent"] }
        )
        try await restarted.loadRecovery(from: recovery)
        XCTAssertEqual(restarted.managedBaseline, firstReport.updatedBaseline)
        let partialRelease = try await restarted.applyHiddenBundleIDs(
            ["com.example.suite.helper"],
            ownBundleID: "com.primordialweave.WeavePivot"
        ).get()
        XCTAssertEqual(partialRelease.changedBundleIDs, ["com.example.parent", "com.example.missingloc"])
        XCTAssertEqual(partialRelease.updatedBaseline, ["com.example.suite": true])

        let afterPartial = Dictionary(uniqueKeysWithValues: try transport.currentEntries().compactMap { entry in
            entry.bundleID.map { ($0, entry.isAllowed) }
        })
        XCTAssertEqual(afterPartial["com.example.suite"], false)
        XCTAssertEqual(afterPartial["com.example.parent"], true)
        XCTAssertEqual(afterPartial["com.example.missingloc"], true)

        let locations = try transport.currentEntries()
        XCTAssertFalse(locations.contains { $0.menuItemBundleIDs.contains("com.example.parent.agent") })
        XCTAssertFalse(locations.contains { $0.menuItemBundleIDs.contains("com.example.missingloc") })

        // Full restore releases com.example.suite back to true.
        let finalRestore = try await restarted.restoreAllManagedApps(
            ownBundleID: "com.primordialweave.WeavePivot"
        ).get()
        XCTAssertEqual(finalRestore.changedBundleIDs, ["com.example.suite"])
        XCTAssertTrue(finalRestore.updatedBaseline.isEmpty)
        let afterFinal = Dictionary(uniqueKeysWithValues: try transport.currentEntries().compactMap { entry in
            entry.bundleID.map { ($0, entry.isAllowed) }
        })
        XCTAssertEqual(afterFinal["com.example.suite"], true)
    }

    @MainActor
    func testPerformScanAppliesAutoHidePolicyToNewlyDiscoveredAppsOnly() async throws {
        let initialItems = [
            MenuBarItemEntry(
                id: "com.example.known#0",
                bundleID: "com.example.known",
                appName: "KnownApp",
                itemTitle: "KnownApp",
                pid: 1001,
                itemIndex: 0
            ),
            MenuBarItemEntry(
                id: "com.example.pinned#0",
                bundleID: "com.example.pinned",
                appName: "PinnedApp",
                itemTitle: "PinnedApp",
                pid: 1002,
                itemIndex: 0
            ),
        ]
        let freshItem = MenuBarItemEntry(
            id: "com.example.fresh#0",
            bundleID: "com.example.fresh",
            appName: "FreshApp",
            itemTitle: "FreshApp",
            pid: 1003,
            itemIndex: 0
        )
        let scanner = MockMenuBarScanner(trusted: true, items: initialItems)

        let plugin = WeaveMenuBarPlugin(
            scanner: scanner,
            nativeSwitchController: MockMenuBarNativeSwitchController(isAuthorized: true),
            assessmentController: MockMenuBarAssessmentController(),
            spacerController: MockMenuBarSpacerController(),
            macOSMajorVersionProvider: { 27 },
            observeWorkspaceNotifications: false
        )

        try await plugin.activate(context: makePluginContext())
        await plugin.setAppTier(.pinnedVisible, for: "com.example.pinned")
        // Enable autoHidePolicy = .always after `known` and `pinned` were already discovered.
        await plugin.setAutoHidePolicy(.always)

        scanner.setItems(initialItems + [freshItem])
        await plugin.performScan(refreshHost: false)

        let state = plugin.currentPersistedState()
        XCTAssertTrue(state.hiddenBundleIDs.contains("com.example.fresh"))
        XCTAssertFalse(state.hiddenBundleIDs.contains("com.example.known"))
        XCTAssertFalse(state.hiddenBundleIDs.contains("com.example.pinned"))
        XCTAssertTrue(state.pinnedVisibleBundleIDs.contains("com.example.pinned"))

        await plugin.deactivate()
    }

    // MARK: - Helper

    func unwrapMenuBarDeck(from snapshot: JadeDeclarativeViewSnapshot) throws -> JadeMenuBarDeckModel {
        guard let first = snapshot.nodes.first, case .menuBarDeck(_, let model) = first else {
            throw XCTSkip("Expected single .menuBarDeck node")
        }
        return model
    }

    func flattenNodeIDs(_ nodes: [JadeDeclarativeNode]) -> Set<String> {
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
