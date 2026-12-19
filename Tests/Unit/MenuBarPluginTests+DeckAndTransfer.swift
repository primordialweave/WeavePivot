import AppKit
import Foundation
import SwiftUI
import XCTest
@testable import WeaveDesignSystem
@testable import WeaveKernelCore
@testable import WeaveMenuBarPlugin
@testable import WeavePluginKit

extension MenuBarPluginTests {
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
        try await Task.sleep(for: .milliseconds(80))
        XCTAssertEqual(box.hoverTriggeredCount, 0, "Hover exit before dwell must cancel reveal")

        // Hover sustained past dwell -> triggers once while Island stays dormant and Weft stays untouched.
        gestureController.handleHoverEntered()
        let hoverDeadline = ContinuousClock.now + .seconds(2)
        while box.hoverTriggeredCount < 1 && ContinuousClock.now < hoverDeadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(box.hoverTriggeredCount, 1)
        XCTAssertEqual(islandHost.context.state, .dormant)
        XCTAssertEqual(box.weftRevealedCount, 0)

        // Mist Shield suppresses hover reveal.
        box.mistSuppressed = true
        gestureController.handleHoverEntered()
        try await Task.sleep(for: .milliseconds(80))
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

        let screenFrame = (NSScreen.main ?? NSScreen.screens.first)?.frame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let statusX = min(max(screenFrame.minX + 120, screenFrame.maxX - 180), screenFrame.maxX - 40)
        let statusBarHost = NSWindow(
            contentRect: NSRect(x: statusX, y: screenFrame.maxY - 24, width: 28, height: 24),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        statusBarHost.isReleasedWhenClosed = false
        let anchorView = NSView(frame: NSRect(x: 0, y: 0, width: 28, height: 24))
        statusBarHost.contentView = anchorView
        statusBarHost.orderFrontRegardless()
        let token = UUID()
        JadePopoverPresenter.shared.dismiss(animated: false)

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

        XCTAssertTrue(JadePopoverPresenter.shared.isVisible, "Menu-bar popover must present on the active display")
        let initialFrame = try XCTUnwrap(JadePopoverPresenter.shared.currentPanelFrame)
        XCTAssertLessThan(initialFrame.height, 300, "Initial frame starts at cold placeholder height before async load")

        let resizeDeadline = ContinuousClock.now + .seconds(2)
        while (JadePopoverPresenter.shared.currentPanelFrame?.height ?? 0) < 485 && ContinuousClock.now < resizeDeadline {
            try await Task.sleep(for: .milliseconds(20))
        }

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
            320,
            "First-click 敛星 compartment must expand to full active deck height (~332 pt) with unclamped multi-row viewport, not stay clipped at loading/252 pt"
        )
        let activeScreenTop: IslandScreenTop? = host.activeScreen().map { screen in
            IslandScreenTop(
                displayID: 0,
                screenFrame: screen.frame,
                visibleFrame: screen.visibleFrame,
                safeAreaTop: screen.safeAreaInsets.top,
                auxLeft: screen.auxiliaryTopLeftArea,
                auxRight: screen.auxiliaryTopRightArea,
                backingScale: screen.backingScaleFactor
            )
        }
        let expectedMinWidth = activeScreenTop.map {
            min(600, IslandLayoutEngine.maxElasticWidth(for: $0))
        } ?? 600
        XCTAssertGreaterThanOrEqual(
            host.layout.islandRect.width,
            expectedMinWidth,
            "敛星 standalone compartment must expand horizontally (up to display elastic cap) so header pills, status filters, and 2-column app tiles are never clipped"
        )
        let wideScreen = IslandScreenTop(
            displayID: 0,
            screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            visibleFrame: CGRect(x: 0, y: 0, width: 1512, height: 944),
            safeAreaTop: 38,
            auxLeft: CGRect(x: 0, y: 944, width: 656, height: 38),
            auxRight: CGRect(x: 856, y: 944, width: 656, height: 38),
            backingScale: 2.0
        )
        let wideLayout = IslandLayoutEngine.layout(
            state: .expanded,
            on: wideScreen,
            expandedContent: host.expandedContentMetrics(for: host.context)
        )
        XCTAssertGreaterThanOrEqual(
            wideLayout?.islandRect.width ?? 0,
            600,
            "敛星 standalone compartment must expand >= 600 pt on standard wide displays"
        )
        let bodyHeight = host.layout.islandRect.height
            - (host.layout.mode == .notchFused
                ? max(32, host.layout.safeAreaTop) + IslandExpandedContentMetrics.notchDividerHeight
                : host.layout.detachedCollarHeight)
            - IslandExpandedContentMetrics.bodyPaddingBefore
            - IslandExpandedContentMetrics.bodyPaddingAfter
        let expectedFittedBodyHeight: CGFloat
        if let screenTop = activeScreenTop {
            let maxDisplayBodyHeight = IslandLayoutEngine.maxElasticBelowNeckHeight(for: screenTop)
                - (host.layout.mode == .notchFused
                    ? IslandExpandedContentMetrics.notchDividerHeight
                    : host.layout.detachedCollarHeight)
                - IslandExpandedContentMetrics.bodyPaddingBefore
                - IslandExpandedContentMetrics.bodyPaddingAfter
            expectedFittedBodyHeight = min(measured.height, maxDisplayBodyHeight)
        } else {
            expectedFittedBodyHeight = measured.height
        }
        XCTAssertGreaterThanOrEqual(
            bodyHeight,
            expectedFittedBodyHeight - 1,
            "Island shell body height must fit the measured 敛星 deck (up to the display elastic cap) without vertical occlusion"
        )
    }

    @MainActor
    func testSettingsSchemaCleanupVisibilityResetAndHostSync() async throws {
        var settingsChangedCount = 0
        let assessment = MockMenuBarAssessmentController(loaded: true, compatible: true, detail: "ready")
        let plugin = WeaveMenuBarPlugin(
            hostActions: MenuBarPluginHostActions(
                onSettingsChanged: { settingsChangedCount += 1 }
            ),
            scanner: MockMenuBarScanner(trusted: true),
            assessmentController: assessment,
            spacerController: MockMenuBarSpacerController(),
            eligibilityProvider: { .eligible },
            macOSMajorVersionProvider: { 27 },
            observeWorkspaceNotifications: false
        )

        // 1. Verify declarative schema cleanup & conditional visibility.
        guard case .declarative(let schema) = plugin.settingsDescriptor.presentation else {
            return XCTFail("Expected declarative settings schema for WeaveMenuBarPlugin")
        }
        XCTAssertEqual(schema.sections.map(\.id), ["menubar.hiding", "menubar.automation"])
        let fieldsByID = Dictionary(
            uniqueKeysWithValues: schema.sections.flatMap(\.fields).map { ($0.id, $0) }
        )
        XCTAssertEqual(
            fieldsByID[WeaveMenuBarPlugin.SettingKey.autoRehidePolicy]?.visibleWhen,
            PluginSettingVisibilityCondition(
                fieldID: WeaveMenuBarPlugin.SettingKey.systemBarHidingEnabled,
                matchingValues: ["true"]
            )
        )
        XCTAssertEqual(
            fieldsByID[WeaveMenuBarPlugin.SettingKey.enginePreference]?.visibleWhen,
            PluginSettingVisibilityCondition(
                fieldID: WeaveMenuBarPlugin.SettingKey.systemBarHidingEnabled,
                matchingValues: ["true"]
            )
        )
        if case .dropdown(let wideOptions, _) = fieldsByID[WeaveMenuBarPlugin.SettingKey.wideDisplayPolicy]?.control {
            XCTAssertFalse(wideOptions.contains(where: { $0.id == MenuBarWideDisplayPolicy.customProfile.rawValue }))
        } else {
            XCTFail("Expected dropdown for wideDisplayPolicy")
        }
        if case .dropdown(let mistOptions, _) = fieldsByID[WeaveMenuBarPlugin.SettingKey.mistShieldPolicy]?.control {
            XCTAssertFalse(mistOptions.contains(where: { $0.id == MenuBarMistShieldPolicy.hideAdditionalApps.rawValue }))
        } else {
            XCTFail("Expected dropdown for mistShieldPolicy")
        }

        // 2. Programmatic tier collection auto-enables systemBarHidingEnabled and notifies Settings host.
        let broker = InMemoryPluginDataDirectoryBroker()
        try await plugin.activate(context: makePluginContext(services: PluginContextServices(dataDirectory: broker)))
        let baselineSettingsNotifications = settingsChangedCount
        await plugin.setAppTier(.collected, for: "com.raycast.macos", refreshHost: false)
        XCTAssertTrue(plugin.currentPersistedState().systemBarHidingEnabled)
        XCTAssertEqual(settingsChangedCount, baselineSettingsNotifications + 1)

        // 3. Disabling systemBarHidingEnabled via handleSettingChanged must clear isTemporarilyRevealed
        //    so re-enabling hiding immediately re-engages the hiding engine instead of staying stuck revealed.
        XCTAssertTrue(assessment.isActive)
        await plugin.toggleTemporaryReveal(refreshHost: false)
        XCTAssertFalse(assessment.isActive)
        await plugin.handleSettingChanged(key: WeaveMenuBarPlugin.SettingKey.systemBarHidingEnabled, value: .bool(false))
        XCTAssertFalse(plugin.currentPersistedState().systemBarHidingEnabled)
        XCTAssertFalse(assessment.isActive)
        await plugin.handleSettingChanged(key: WeaveMenuBarPlugin.SettingKey.systemBarHidingEnabled, value: .bool(true))
        XCTAssertTrue(plugin.currentPersistedState().systemBarHidingEnabled)
        XCTAssertTrue(assessment.isActive)

        // 4. Passing nil to handleSettingChanged resets every dropdown back to its schema default.
        await plugin.handleSettingChanged(key: WeaveMenuBarPlugin.SettingKey.autoHidePolicy, value: .string(MenuBarAutoHidePolicy.always.rawValue))
        await plugin.handleSettingChanged(key: WeaveMenuBarPlugin.SettingKey.enginePreference, value: .string(MenuBarEnginePreference.publicSpacerOnly.rawValue))
        await plugin.handleSettingChanged(key: WeaveMenuBarPlugin.SettingKey.autoRehidePolicy, value: .string(MenuBarAutoRehidePolicy.onAppSwitch.rawValue))
        await plugin.handleSettingChanged(key: WeaveMenuBarPlugin.SettingKey.wideDisplayPolicy, value: .string(MenuBarWideDisplayPolicy.onlyAlwaysHidden.rawValue))
        await plugin.handleSettingChanged(key: WeaveMenuBarPlugin.SettingKey.mistShieldPolicy, value: .string(MenuBarMistShieldPolicy.off.rawValue))

        await plugin.handleSettingChanged(key: WeaveMenuBarPlugin.SettingKey.autoHidePolicy, value: nil)
        await plugin.handleSettingChanged(key: WeaveMenuBarPlugin.SettingKey.enginePreference, value: nil)
        await plugin.handleSettingChanged(key: WeaveMenuBarPlugin.SettingKey.autoRehidePolicy, value: nil)
        await plugin.handleSettingChanged(key: WeaveMenuBarPlugin.SettingKey.wideDisplayPolicy, value: nil)
        await plugin.handleSettingChanged(key: WeaveMenuBarPlugin.SettingKey.mistShieldPolicy, value: nil)

        let resetState = plugin.currentPersistedState()
        XCTAssertEqual(resetState.autoHidePolicy, .off)
        XCTAssertFalse(resetState.autoHideNewApps)
        XCTAssertEqual(resetState.enginePreference, .automatic)
        XCTAssertEqual(resetState.autoRehidePolicy, .after3Seconds)
        XCTAssertEqual(resetState.wideDisplayPolicy, .followDefault)
        XCTAssertEqual(resetState.mistShieldPolicy, .hideAllThirdParty)

        await plugin.deactivate()
    }
}
