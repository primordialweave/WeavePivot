import AppKit
import Foundation
import SwiftUI
import XCTest
@testable import WeaveDesignSystem
@testable import WeaveKernelCore
@testable import WeaveMenuBarPlugin
@testable import WeavePluginKit

extension MenuBarPluginTests {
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
        let immediateDeadline = ContinuousClock.now + .seconds(3)
        while (assessment.appliedAllowlists.last?.contains("com.raycast.macos") ?? true) && ContinuousClock.now < immediateDeadline {
            try await Task.sleep(for: .milliseconds(25))
        }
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

        let rehideDeadline = ContinuousClock.now + .seconds(2)
        while (!assessment.isActive || (assessment.appliedAllowlists.last?.contains("com.raycast.macos") ?? true))
            && ContinuousClock.now < rehideDeadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertTrue(assessment.isActive)
        XCTAssertFalse(try XCTUnwrap(assessment.appliedAllowlists.last).contains("com.raycast.macos"))

        await plugin.deactivate()
    }

    @MainActor
    func testExternalWindowPopoverIsNotAnchoredToIslandWindow() {
        let screenFrame = (NSScreen.main ?? NSScreen.screens.first)?.frame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let statusX = min(max(screenFrame.minX + 120, screenFrame.maxX - 180), screenFrame.maxX - 40)
        let statusBarHost = NSWindow(
            contentRect: NSRect(x: statusX, y: screenFrame.maxY - 24, width: 28, height: 24),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        let islandHost = NSWindow(
            contentRect: NSRect(x: screenFrame.midX - 110, y: screenFrame.maxY - 38, width: 220, height: 38),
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

        func assertLianxingCompartmentActive(_ stageLabel: String) throws {
            XCTAssertEqual(host.context.activePluginCompartmentID, WeaveMenuBarPlugin.widgetID, "\(stageLabel): activePluginCompartmentID")
            let snapshot = try XCTUnwrap(
                host.widgetSnapshot(widgetID: WeaveMenuBarPlugin.widgetID, isCompartment: true),
                "\(stageLabel): compartment snapshot should be cached"
            )
            guard case .menuBarDeck(_, let deckModel) = snapshot.nodes.first else {
                return XCTFail("\(stageLabel): expected .menuBarDeck snapshot node")
            }
            XCTAssertEqual(deckModel.layout, .compartment, "\(stageLabel): compartment should project .compartment layout")
            XCTAssertTrue(
                deckModel.items.contains(where: { $0.appName.contains("Raycast") || $0.appName.contains("Docker") }),
                "\(stageLabel): compartment snapshot should contain scanned apps, got: \(deckModel.items.map(\.appName))"
            )
            let measured = try XCTUnwrap(
                host.measuredPluginCompartment,
                "\(stageLabel): live LianxingCompartmentDeckView should report measured height in warmTabDeck"
            )
            XCTAssertEqual(measured.widgetID, WeaveMenuBarPlugin.widgetID, "\(stageLabel): measured widgetID")
            XCTAssertGreaterThanOrEqual(measured.height, 300, "\(stageLabel): State 02 Expanded Constellation should render full height")
        }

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
        try assertLianxingCompartmentActive("Seq1")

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
        try assertLianxingCompartmentActive("Seq3")

        // Sequence 4: dormant -> selectPluginCompartment directly (open from menubar icon)
        // + trigger on-demand search focus (Decision A4) to confirm live search field mounts in panelRoot.
        host.collapseForExternalStage()
        try await Task.sleep(for: .milliseconds(250))
        host.selectPluginCompartment(WeaveMenuBarPlugin.widgetID)
        await host.refreshActiveIslandWidgetSnapshotsNow()
        try await Task.sleep(for: .milliseconds(350))
        try assertLianxingCompartmentActive("Seq4")

        plugin.autoFocusSearchToken &+= 1
        await host.refreshActiveIslandWidgetSnapshotsNow()
        try await Task.sleep(for: .milliseconds(250))
        let strings4 = collectStrings(in: panelRoot)
        XCTAssertTrue(
            strings4.contains(where: { $0.contains("menubar") }),
            "Seq4 on-demand search ribbon should mount search field inside live panelRoot, got: \(Array(Set(strings4)).prefix(20))"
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

        let claudeDeadline = ContinuousClock.now + .seconds(2)
        while (!assessment.isActive || (assessment.appliedAllowlists.last ?? []).contains("com.anthropic.claudefordesktop"))
            && ContinuousClock.now < claudeDeadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertTrue(assessment.isActive)
        XCTAssertFalse((assessment.appliedAllowlists.last ?? []).contains("com.anthropic.claudefordesktop"))
        XCTAssertFalse((assessment.appliedAllowlists.last ?? []).contains("com.netease.163music"))

        // Triggering Netease (cached from earlier scan) must also work cleanly while Claude stays hidden.
        let triggeredNetease = await plugin.triggerItem(id: try XCTUnwrap(neteaseApp.primaryItemID))
        XCTAssertTrue(triggeredNetease)
        XCTAssertEqual(scanner.triggeredEntries().last?.id, netease.id)
        XCTAssertFalse((assessment.appliedAllowlists.last ?? []).contains("com.anthropic.claudefordesktop"))

        let neteaseDeadline = ContinuousClock.now + .seconds(2)
        while (assessment.appliedAllowlists.last ?? []).contains("com.netease.163music") && ContinuousClock.now < neteaseDeadline {
            try await Task.sleep(for: .milliseconds(20))
        }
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

        @MainActor
        func waitForAllowlist(
            timeout: Duration = .seconds(2),
            predicate: ([String]) -> Bool
        ) async throws {
            let deadline = ContinuousClock.now + timeout
            while ContinuousClock.now < deadline {
                if let last = assessment.appliedAllowlists.last, predicate(last) {
                    return
                }
                try await Task.sleep(for: .milliseconds(20))
            }
        }

        // 1. Publishing `.workspaceProfileChanged("focusPresentation")` hides ALL third-party apps
        //    while keeping `ownBundleID` and `com.apple.*` intact.
        await eventBus.publish(.workspaceProfileChanged(profileID: "focusPresentation"))
        try await waitForAllowlist { !$0.contains("com.raycast.macos") && !$0.contains("com.1password.1password") }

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
        try await waitForAllowlist { $0.contains("com.raycast.macos") && $0.contains("com.1password.1password") }

        let restoredAfterFocus = try XCTUnwrap(assessment.appliedAllowlists.last)
        XCTAssertTrue(restoredAfterFocus.contains("com.raycast.macos"))
        XCTAssertFalse(restoredAfterFocus.contains("com.docker.docker"))
        XCTAssertTrue(restoredAfterFocus.contains("com.1password.1password"))

        // 2. Mist Shield `.hideAdditionalApps` adds specific sensitive apps strictly (even under Temporary Reveal).
        await plugin.setMistShieldPolicy(.hideAdditionalApps, additionalHiddenBundleIDs: ["com.raycast.macos"])
        await eventBus.publish(.mistShieldChanged(enabled: true))
        try await waitForAllowlist { !$0.contains("com.raycast.macos") && $0.contains("com.1password.1password") }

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
        try await waitForAllowlist { $0.contains("com.raycast.macos") && $0.contains("com.1password.1password") }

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
}
