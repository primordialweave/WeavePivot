import AppKit
import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
import XCTest
@testable import WeavePluginKit
@testable import WeaveKernelCore
@testable import WeaveServices
@testable import WeaveFlowEngine
@testable import WeaveDesignSystem
@testable import WeaveMediaUI
@testable import WeaveCalendarPlugin
@testable import WeaveCapturePlugin
@testable import WeaveClipboardPlugin
@testable import WeaveFlowPlugin
@testable import WeaveMediaControlPlugin
@testable import WeaveQuickNotePlugin

extension IslandStageTests {
    @MainActor
    func testIsland3WidgetSizeAndCompartmentReconfigUpdatesSnapshotsAndJadePillSelection() async throws {
        // 1. Regression guard: JadePill(selected: true, emphasis: .soft) MUST render prominently (never silently overwritten by `.soft`).
        let selectedPill = JadePill("2×1", icon: .check, selected: true, emphasis: .soft, height: 26, horizontalPadding: 9)
            .padding(6)
            .environment(\.colorScheme, .dark)
        let unselectedPill = JadePill("2×1", icon: .check, selected: false, emphasis: .soft, height: 26, horizontalPadding: 9)
            .padding(6)
            .environment(\.colorScheme, .dark)
        let selImg = try XCTUnwrap(renderInteractivePillCGImage(selectedPill, size: CGSize(width: 84, height: 42)))
        let unselImg = try XCTUnwrap(renderInteractivePillCGImage(unselectedPill, size: CGSize(width: 84, height: 42)))
        let selData = try XCTUnwrap(selImg.dataProvider?.data as Data?)
        let unselData = try XCTUnwrap(unselImg.dataProvider?.data as Data?)
        XCTAssertNotEqual(selData, unselData, "Selected JadePill must visually differ from unselected soft JadePill")

        // 2. Regression guard: Rendering the same widget across small1x1 / wide2x1 / canvas2x2 produces distinct adaptive layouts.
        let notePlugin = QuickNotePlugin()
        await notePlugin.seedItemsForTesting([
            QuickNoteItem(text: "Check Bento resize", isDone: false),
            QuickNoteItem(text: "Check top-wing compartment", isDone: false)
        ])
        let wideSnap = await notePlugin.renderIslandWidget(
            widgetID: QuickNotePlugin.widgetID,
            size: .wide2x1,
            isCompartment: false,
            fieldValues: [:]
        )
        let smallSnap = await notePlugin.renderIslandWidget(
            widgetID: QuickNotePlugin.widgetID,
            size: .small1x1,
            isCompartment: false,
            fieldValues: [:]
        )
        let canvasSnap = await notePlugin.renderIslandWidget(
            widgetID: QuickNotePlugin.widgetID,
            size: .canvas2x2,
            isCompartment: false,
            fieldValues: [:]
        )
        let wideJSON = try String(data: JSONEncoder().encode(wideSnap), encoding: .utf8) ?? ""
        let smallJSON = try String(data: JSONEncoder().encode(smallSnap), encoding: .utf8) ?? ""
        let canvasJSON = try String(data: JSONEncoder().encode(canvasSnap), encoding: .utf8) ?? ""
        XCTAssertTrue(wideJSON.contains("quicknote.deck") && wideJSON.contains("wide2x1"), "wide2x1 should render obsidian note deck with wide2x1 layout")
        XCTAssertTrue(smallJSON.contains("quicknote.deck") && smallJSON.contains("compact1x1"), "small1x1 should render obsidian note deck with compact1x1 layout")
        XCTAssertTrue(canvasJSON.contains("quicknote.deck") && canvasJSON.contains("canvas2x2"), "canvas2x2 should render obsidian note deck with canvas2x2 layout")
    }

    @MainActor
    func testIsland3Step3MediaControlDormantLiveWingPriorityAndSatelliteTap() async throws {
        final class TestMistBox: @unchecked Sendable {
            private let lock = NSLock()
            private var value = false
            var isEnabled: Bool { lock.withLock { value } }
            func set(_ next: Bool) { lock.withLock { value = next } }
        }

        let mist = TestMistBox()
        let tracks = [
            MediaPlaybackSnapshot(
                player: .appleMusic,
                state: .playing,
                trackTitle: "Celadon Rain",
                artist: "Studio Jade",
                album: "Primordial",
                automationState: .authorized
            ),
            MediaPlaybackSnapshot(
                player: .appleMusic,
                state: .playing,
                trackTitle: "Obsidian Moon",
                artist: "Studio Jade",
                album: "Primordial",
                automationState: .authorized
            )
        ]
        let mockMedia = MockMediaControlProvider(tracks: tracks, automationState: .authorized)
        let mediaPlugin = MediaControlPlugin(
            provider: mockMedia,
            hostActions: MediaControlPluginHostActions(
                isMistEnabled: { mist.isEnabled },
                localize: { $0 }
            )
        )

        let now = Date()
        let mockCal = MockCalendarEventProvider(
            state: .authorized,
            events: [
                CalendarAgendaItem(
                    id: "wing-ev-1",
                    title: "Island Review",
                    startDate: now.addingTimeInterval(12 * 60),
                    endDate: now.addingTimeInterval(42 * 60),
                    calendarTitle: "Work"
                )
            ]
        )
        let calPlugin = CalendarPlugin(
            provider: mockCal,
            hostActions: CalendarPluginHostActions(
                isMistEnabled: { mist.isEnabled },
                localize: { $0 }
            ),
            nowProvider: { now }
        )

        let registry = PluginRegistry()
        try await registry.register(mediaPlugin)
        try await registry.register(calPlugin)
        try await registry.activate(id: MediaControlPlugin.pluginID)
        try await registry.activate(id: CalendarPlugin.pluginID)

        // 1. Media widget renders distinct adaptive 1x1, 2x1, and compartment views with dedicated skipPrevious/pause/skipNext icons.
        let wideSnap = await mediaPlugin.renderIslandWidget(widgetID: MediaControlPlugin.widgetID, size: .wide2x1, isCompartment: false, fieldValues: [:])
        let wideJSON = try String(data: JSONEncoder().encode(wideSnap), encoding: .utf8) ?? ""
        XCTAssertTrue(wideJSON.contains("Celadon Rain"))
        XCTAssertTrue(wideJSON.contains("skipPrevious"))
        XCTAssertTrue(wideJSON.contains("pause"))
        XCTAssertTrue(wideJSON.contains("skipNext"))

        let compSnap = await mediaPlugin.renderIslandWidget(widgetID: MediaControlPlugin.widgetID, size: .wide2x1, isCompartment: true, fieldValues: [:])
        let compJSON = try String(data: JSONEncoder().encode(compSnap), encoding: .utf8) ?? ""
        XCTAssertTrue(compJSON.contains("media.action.previous"))
        XCTAssertTrue(compJSON.contains("media.action.pause"))
        XCTAssertTrue(compJSON.contains("media.action.next"))

        // 2. Transport actions advance track and toggle play/pause cleanly.
        let nextSnap = await mediaPlugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(pluginID: MediaControlPlugin.pluginID, surfaceID: MediaControlPlugin.widgetID, actionID: "media.next"),
            widgetID: MediaControlPlugin.widgetID,
            size: .wide2x1,
            isCompartment: false
        )
        let nextJSON = try String(data: JSONEncoder().encode(nextSnap), encoding: .utf8) ?? ""
        XCTAssertTrue(nextJSON.contains("Obsidian Moon"))

        // 3. Dormant Live Wing arbitration via PluginRegistry: urgent Calendar meeting (priority 25) preempts playing Music (priority 18).
        let bothWings = await registry.activeIslandLiveWingSnapshots()
        XCTAssertEqual(bothWings.count, 2)
        XCTAssertEqual(bothWings[0].snapshot.widgetID, CalendarPlugin.widgetID)
        XCTAssertEqual(bothWings[0].snapshot.rightLabel, "12m")
        XCTAssertEqual(bothWings[0].snapshot.badgeCount, 12)
        XCTAssertEqual(bothWings[0].snapshot.priority, 25)
        XCTAssertEqual(bothWings[1].snapshot.widgetID, MediaControlPlugin.widgetID)
        XCTAssertEqual(bothWings[1].snapshot.rightLabel, "♪")
        XCTAssertEqual(bothWings[1].snapshot.priority, 18)

        let calSatellite = IslandSatelliteBadgeModel.widget(
            widgetID: bothWings[0].snapshot.widgetID,
            iconName: bothWings[0].snapshot.iconName,
            badgeText: bothWings[0].snapshot.badgeCount.map { "\($0)" },
            isUrgent: bothWings[0].snapshot.priority >= 20
        )
        XCTAssertEqual(calSatellite.countText, "12")
        XCTAssertEqual(calSatellite.iconName, .calendar)

        // When no imminent meeting exists, playing Music seamlessly wins the dormant live wing.
        await mockCal.setState(.authorized, events: [])
        let musicOnlyWings = await registry.activeIslandLiveWingSnapshots()
        XCTAssertEqual(musicOnlyWings.count, 1)
        XCTAssertEqual(musicOnlyWings[0].snapshot.widgetID, MediaControlPlugin.widgetID)
        XCTAssertEqual(musicOnlyWings[0].snapshot.rightLabel, "♪")
        let musicSatellite = IslandSatelliteBadgeModel.widget(
            widgetID: musicOnlyWings[0].snapshot.widgetID,
            iconName: musicOnlyWings[0].snapshot.iconName,
            badgeText: nil,
            isUrgent: false
        )
        XCTAssertNil(musicSatellite.countText)
        XCTAssertEqual(musicSatellite.iconName, .music)

        // Pausing playback clears Music live wing cleanly.
        _ = await mediaPlugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(pluginID: MediaControlPlugin.pluginID, surfaceID: MediaControlPlugin.widgetID, actionID: "media.playPause"),
            widgetID: MediaControlPlugin.widgetID,
            size: .wide2x1,
            isCompartment: false
        )
        let pausedWings = await registry.activeIslandLiveWingSnapshots()
        XCTAssertTrue(pausedWings.isEmpty)

        // Re-playing + enabling Mist Shield redacts track title and suppresses dormant live wing.
        _ = await mediaPlugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(pluginID: MediaControlPlugin.pluginID, surfaceID: MediaControlPlugin.widgetID, actionID: "media.playPause"),
            widgetID: MediaControlPlugin.widgetID,
            size: .wide2x1,
            isCompartment: false
        )
        mist.set(true)
        let mistSnap = await mediaPlugin.renderIslandWidget(widgetID: MediaControlPlugin.widgetID, size: .wide2x1, isCompartment: false, fieldValues: [:])
        let mistJSON = try String(data: JSONEncoder().encode(mistSnap), encoding: .utf8) ?? ""
        XCTAssertFalse(mistJSON.contains("Obsidian Moon"))
        XCTAssertEqual(mistSnap.subtitle, "island.action.mist")
        guard case .mediaDeck(_, let maskedModel) = mistSnap.nodes.first else {
            return XCTFail("Expected a redacted media deck")
        }
        XCTAssertEqual(maskedModel.subtitle, mistSnap.subtitle)
        let mistWing = await mediaPlugin.islandLiveWingSnapshot(widgetID: MediaControlPlugin.widgetID)
        XCTAssertNil(mistWing)

        await registry.deactivateAll()
    }

    @MainActor
    func testIsland3Step3ExternalJSCAndExtensionKitPluginsContributeDualFormIslandWidgets() async throws {
        // 1. Real third-party `.weaveplugin` JSC bundle with `contributions.json` declaring `islandWidgets` + isolated localization.
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("weavepivot-ext-island-\(UUID().uuidString)", isDirectory: true)
        let bundleURL = tempRoot.appendingPathComponent("com.demo.pomodoro.weaveplugin", isDirectory: true)
        try FileManager.default.createDirectory(at: bundleURL, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let manifest = PluginManifest(
            id: "com.demo.pomodoro",
            displayNameKey: "pomodoro.plugin.title",
            summaryKey: "pomodoro.plugin.summary",
            iconName: "clock",
            version: "1.0.0",
            minKernelVersion: "0.1.0",
            tier: .jscScript,
            requiredCapabilities: [.localProcessStatus],
            activationEvents: [.onLaunch],
            canDisable: true
        )
        try JSONEncoder().encode(manifest).write(to: bundleURL.appendingPathComponent("manifest.json"))

        // Include both a valid widget (with attempted spoofed pluginID) and a forbidden `builtin.` widget ID.
        let contributionsJSON = """
        {
          "islandWidgets": [
            {
              "id": "com.demo.pomodoro.timer",
              "pluginID": "builtin.calendar",
              "displayNameKey": "pomodoro.widget.title",
              "iconName": "clock",
              "supportedSizes": ["small1x1", "wide2x1"],
              "defaultSize": "wide2x1",
              "placement": "both",
              "supportsDormantLiveWing": true
            },
            {
              "id": "builtin.spoofed.widget",
              "displayNameKey": "bad",
              "iconName": "bolt"
            }
          ]
        }
        """
        try Data(contributionsJSON.utf8).write(to: bundleURL.appendingPathComponent("contributions.json"))

        let stringsJSON = """
        {
          "sourceLanguage": "en",
          "strings": {
            "pomodoro.widget.title": {
              "localizations": {
                "en": { "stringUnit": { "state": "translated", "value": "Pomodoro Focus" } },
                "zh-Hans": { "stringUnit": { "state": "translated", "value": "番茄专注" } }
              }
            }
          }
        }
        """
        try Data(stringsJSON.utf8).write(to: bundleURL.appendingPathComponent("Localizable.xcstrings"))

        let script = """
        let running = false;
        let rev = 1;
        function buildSnapshot(widgetID, size, isComp) {
          return {
            title: "pomodoro.widget.title",
            subtitle: running ? "24:59" : "25:00",
            iconName: "clock",
            revision: rev,
            nodes: [
              {
                text: { id: "p.status", content: running ? "Focusing" : "Ready", style: "sectionHeader" }
              },
              {
                actionButton: {
                  id: "p.toggle",
                  title: running ? "Pause" : "Start",
                  iconName: running ? "pause" : "play",
                  actionID: "pomodoro.toggle",
                  emphasis: "primary"
                }
              }
            ]
          };
        }
        module.exports = {
          activate() {},
          renderIslandWidget(widgetID, size, isComp, fields) {
            return buildSnapshot(widgetID, size, isComp);
          },
          handleIslandWidgetAction(actionID, widgetID, size, isComp, fields) {
            if (actionID === "pomodoro.toggle") {
              running = !running;
              rev += 1;
            }
            return buildSnapshot(widgetID, size, isComp);
          },
          islandLiveWingSnapshot(widgetID) {
            return running ? {
              widgetID: widgetID,
              iconName: "clock",
              leftLabel: "Focus",
              rightLabel: "25m",
              badgeCount: 25,
              priority: 99
            } : null;
          }
        };
        """
        try Data(script.utf8).write(to: bundleURL.appendingPathComponent("index.js"))

        let registry = PluginRegistry()
        let localizer = PluginLocalizer()
        await registry.setLocalizer(localizer)
        let manager = ExternalPluginManager(
            mode: .ephemeral,
            registry: registry,
            settingsStore: PluginSettingsStore(mode: .ephemeral),
            dataStore: PluginDataStore(mode: .ephemeral)
        )
        _ = try await manager.installBundle(at: bundleURL, approvedCapabilities: true, activateImmediately: true)

        // Security check: reserved `builtin.` widget rejected & owner pluginID re-stamped to `com.demo.pomodoro`.
        let widgets = await registry.activeIslandWidgetDescriptors()
        XCTAssertEqual(widgets.count, 1)
        XCTAssertEqual(widgets[0].id, "com.demo.pomodoro.timer")
        XCTAssertEqual(widgets[0].pluginID, "com.demo.pomodoro")

        // Plugin-isolated localization resolves cleanly.
        XCTAssertEqual(
            localizer.resolve(key: "pomodoro.widget.title", pluginID: "com.demo.pomodoro", languageCode: "zh-Hans", hostFallback: { $0 }),
            "番茄专注"
        )
        XCTAssertEqual(
            localizer.resolve(key: "pomodoro.widget.title", pluginID: "com.demo.pomodoro", languageCode: "en", hostFallback: { $0 }),
            "Pomodoro Focus"
        )

        // Render initial widget snapshot & dispatch toggle action inside isolated JSC worker.
        let rawInitial = await registry.renderIslandWidget(pluginID: "com.demo.pomodoro", widgetID: "com.demo.pomodoro.timer", size: .wide2x1, isCompartment: false)
        let initial = try XCTUnwrap(rawInitial)
        XCTAssertEqual(initial.subtitle, "25:00")
        let wingBefore = await registry.activeIslandLiveWingSnapshots()
        XCTAssertTrue(wingBefore.isEmpty)

        let rawToggled = await registry.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(pluginID: "com.demo.pomodoro", surfaceID: "com.demo.pomodoro.timer", actionID: "pomodoro.toggle"),
            widgetID: "com.demo.pomodoro.timer",
            size: .wide2x1,
            isCompartment: false
        )
        let toggled = try XCTUnwrap(rawToggled)
        XCTAssertEqual(toggled.subtitle, "24:59")

        // External live wing priority is clamped <= 19 so untrusted plugins cannot hijack urgent built-in Calendar (25).
        let wingsAfter = await registry.activeIslandLiveWingSnapshots()
        XCTAssertEqual(wingsAfter.count, 1)
        XCTAssertEqual(wingsAfter[0].snapshot.widgetID, "com.demo.pomodoro.timer")
        XCTAssertEqual(wingsAfter[0].snapshot.rightLabel, "25m")
        XCTAssertLessThanOrEqual(wingsAfter[0].snapshot.priority, 19)

        // 2. ExtensionKit out-of-process XPC bridge round-trip for renderIslandWidget / handleIslandWidgetAction / islandLiveWingSnapshot.
        final class MockIslandXPCTransport: @unchecked Sendable, ExtensionKitTransport {
            func launchProcess(onInterruption: @escaping @Sendable () -> Void) async throws {}
            func invalidateProcess() async {}
            func send(_ request: ExtensionKitRequestEnvelope) async throws -> ExtensionKitResponseEnvelope {
                switch request.command {
                case .activate, .deactivate:
                    return ExtensionKitResponseEnvelope(requestID: request.requestID, succeeded: true)
                case .renderIslandWidget:
                    let snap = JadeDeclarativeViewSnapshot(title: "ext.widget", subtitle: "XPC", iconName: "plugins", nodes: [], revision: 1)
                    return ExtensionKitResponseEnvelope(requestID: request.requestID, succeeded: true, payloadJSON: try JSONEncoder().encode(snap))
                case .handleIslandWidgetAction:
                    let snap = JadeDeclarativeViewSnapshot(title: "ext.widget", subtitle: "Acted", iconName: "plugins", nodes: [], revision: 2)
                    return ExtensionKitResponseEnvelope(requestID: request.requestID, succeeded: true, payloadJSON: try JSONEncoder().encode(snap))
                case .islandLiveWingSnapshot:
                    let wing = IslandWidgetLiveWingSnapshot(widgetID: "com.ext.xpc.card", iconName: "plugins", leftLabel: "Sync", rightLabel: "OK", priority: 50)
                    return ExtensionKitResponseEnvelope(requestID: request.requestID, succeeded: true, payloadJSON: try JSONEncoder().encode(wing))
                default:
                    return ExtensionKitResponseEnvelope(requestID: request.requestID, succeeded: false)
                }
            }
        }

        let extManifest = PluginManifest(
            id: "com.ext.xpc",
            displayNameKey: "ext.title",
            version: "1.0.0",
            minKernelVersion: "0.1.0",
            tier: .extensionKit,
            requiredCapabilities: [.localProcessStatus],
            canDisable: true
        )
        let extPlugin = ExtensionKitHostPlugin(
            manifest: extManifest,
            contributions: ExternalPluginContributionsManifest(
                islandWidgets: [
                    IslandWidgetDescriptor(
                        id: "com.ext.xpc.card",
                        pluginID: "spoofed",
                        displayNameKey: "ext.card",
                        iconName: "plugins",
                        supportsDormantLiveWing: true
                    )
                ]
            ),
            transport: MockIslandXPCTransport()
        )
        try await registry.register(extPlugin)
        try await registry.activate(id: extManifest.id)

        XCTAssertEqual(extPlugin.islandWidgets.first?.pluginID, "com.ext.xpc")
        let rawExtSnap = await registry.renderIslandWidget(pluginID: "com.ext.xpc", widgetID: "com.ext.xpc.card", size: .wide2x1, isCompartment: true)
        let extSnap = try XCTUnwrap(rawExtSnap)
        XCTAssertEqual(extSnap.subtitle, "XPC")
        let rawExtActed = await registry.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(pluginID: "com.ext.xpc", surfaceID: "com.ext.xpc.card", actionID: "refresh"),
            widgetID: "com.ext.xpc.card",
            size: .wide2x1,
            isCompartment: true
        )
        let extActed = try XCTUnwrap(rawExtActed)
        XCTAssertEqual(extActed.subtitle, "Acted")
        let rawExtWing = await extPlugin.islandLiveWingSnapshot(widgetID: "com.ext.xpc.card")
        let extWing = try XCTUnwrap(rawExtWing)
        XCTAssertEqual(extWing.rightLabel, "OK")
        XCTAssertLessThanOrEqual(extWing.priority, 19)

        await registry.deactivateAll()
    }

    @MainActor
    func testAgentPulseCardRedactsToolNameAndBlocksBlindApprovalUnderMistShield() async throws {
        // 1. Working badge must never leak `toolName` when Mist Shield redaction is active.
        XCTAssertEqual(
            IslandAgentPulseCardView.resolvedWorkingBadgeLabel(toolName: "Bash", workingShort: "Working", isRedacted: true),
            "Working"
        )
        XCTAssertEqual(
            IslandAgentPulseCardView.resolvedWorkingBadgeLabel(toolName: "Bash", workingShort: "Working", isRedacted: false),
            "Bash"
        )
        XCTAssertEqual(
            IslandAgentPulseCardView.resolvedWorkingBadgeLabel(toolName: "   ", workingShort: "Working", isRedacted: false),
            "Working"
        )

        // 2. Only strictly non-revealing deny/dismiss actions remain interactive under Mist Shield.
        XCTAssertTrue(IslandAgentPulseCardView.isActionDisabledUnderMist(actionID: "approve", isRedacted: true))
        XCTAssertTrue(IslandAgentPulseCardView.isActionDisabledUnderMist(actionID: "focus", isRedacted: true))
        XCTAssertTrue(IslandAgentPulseCardView.isActionDisabledUnderMist(actionID: "open", isRedacted: true))
        XCTAssertFalse(IslandAgentPulseCardView.isActionDisabledUnderMist(actionID: "deny", isRedacted: true))
        XCTAssertFalse(IslandAgentPulseCardView.isActionDisabledUnderMist(actionID: "dismiss", isRedacted: true))
        XCTAssertFalse(IslandAgentPulseCardView.isActionDisabledUnderMist(actionID: "approve", isRedacted: false))

        // 3. Defense-in-depth host gate blocks all non-safe actions on sensitive pulses while Mist Shield is on.
        let host = IslandStageHost(
            haptics: SilentTestHaptics(),
            localize: { $0 },
            onOpenHub: {},
            onOpenSettings: {}
        )
        defer { host.shutDown() }

        var triggeredActionIDs: [String] = []
        host.onHandleTransientPulseAction = { _, action in
            triggeredActionIDs.append(action.id)
        }

        let approveAction = IslandTransientPulseAction(id: "approve", title: "Allow", iconName: "check", actionID: "zhiwei.agent.approve.req-1")
        let denyAction = IslandTransientPulseAction(id: "deny", title: "Deny", iconName: "close", actionID: "zhiwei.agent.deny.req-1")
        let dismissAction = IslandTransientPulseAction(id: "dismiss", title: "Close", iconName: "close", actionID: "zhiwei.agent.dismiss")
        let focusAction = IslandTransientPulseAction(id: "focus", title: "Jump", iconName: "externalLink", actionID: "zhiwei.agent.focus.sess-1")
        let openAction = IslandTransientPulseAction(id: "open", title: "Open", iconName: "openExternal", actionID: "zhiwei.download.open.1")
        let ejectAction = IslandTransientPulseAction(id: "eject", title: "Eject", iconName: "externalDrive", actionID: "zhiwei.volume.eject.1")
        let revealAction = IslandTransientPulseAction(id: "reveal", title: "Reveal", iconName: "folderOpen", actionID: "zhiwei.download.reveal.1")
        let sensitivePulse = IslandTransientPulse(
            id: "zhiwei.agent.waiting",
            pluginID: "builtin.zhiwei",
            iconName: "bolt",
            label: "Claude",
            value: "rm -rf /tmp/demo",
            durationSeconds: 30,
            priority: 40,
            isSensitive: true,
            actions: [approveAction, denyAction, focusAction, dismissAction]
        )

        host.setMistEnabled(true)
        host.presentTransientPulse(sensitivePulse)
        for blocked in [approveAction, focusAction, openAction, ejectAction, revealAction] {
            host.triggerTransientPulseAction(blocked)
        }
        await Task.yield()
        XCTAssertTrue(triggeredActionIDs.isEmpty, "Mist Shield must fail-closed block all non-safe actions on sensitive pulses")
        XCTAssertEqual(host.activeTransientPulse?.id, sensitivePulse.id)

        host.triggerTransientPulseAction(dismissAction)
        await Task.yield()
        XCTAssertEqual(triggeredActionIDs, ["dismiss"])
        XCTAssertNil(host.activeTransientPulse)

        host.presentTransientPulse(sensitivePulse)
        host.triggerTransientPulseAction(denyAction)
        await Task.yield()
        XCTAssertEqual(triggeredActionIDs, ["dismiss", "deny"])
        XCTAssertNil(host.activeTransientPulse)

        // With Mist Shield disabled, approve dispatches normally.
        host.setMistEnabled(false)
        host.presentTransientPulse(sensitivePulse)
        host.triggerTransientPulseAction(approveAction)
        await Task.yield()
        XCTAssertEqual(triggeredActionIDs, ["dismiss", "deny", "approve"])
    }

    func testCalendarEventScopedMeetingURLDoesNotFallbackToUnrelatedNextMeeting() async throws {
        final class ActionRecorder: @unchecked Sendable {
            private let lock = NSLock()
            private var openedURLs: [URL] = []
            func recordURL(_ url: URL) { lock.withLock { openedURLs.append(url) } }
            var urls: [URL] { lock.withLock { openedURLs } }
        }
        final class PasteboardCapture: @unchecked Sendable, PluginPasteboardBroker {
            private let lock = NSLock()
            private var copied: [String] = []
            var copiedTexts: [String] { lock.withLock { copied } }
            func readCurrentText() async -> String? { nil }
            func writeText(_ text: String, currentHostOnly: Bool) async -> Bool {
                lock.withLock { copied.append(text) }
                return true
            }
            func writePNGImage(_ pngData: Data, currentHostOnly: Bool) async -> Bool { false }
        }

        let fixedNow = Date(timeIntervalSince1970: 1_796_280_000)
        let events = [
            CalendarAgendaItem(
                id: "ev-with-link",
                title: "Design Sync",
                startDate: fixedNow.addingTimeInterval(15 * 60),
                endDate: fixedNow.addingTimeInterval(45 * 60),
                isAllDay: false,
                calendarTitle: "Work",
                meetingURLString: "https://meet.example.com/design-sync"
            ),
            CalendarAgendaItem(
                id: "ev-no-link",
                title: "In-Person Coffee",
                startDate: fixedNow.addingTimeInterval(90 * 60),
                endDate: fixedNow.addingTimeInterval(120 * 60),
                isAllDay: false,
                calendarTitle: "Personal",
                meetingURLString: nil
            )
        ]

        let recorder = ActionRecorder()
        let pasteboard = PasteboardCapture()
        let plugin = CalendarPlugin(
            provider: MockCalendarEventProvider(state: .authorized, events: events),
            hostActions: CalendarPluginHostActions(
                isMistEnabled: { false },
                localize: { $0 },
                openURL: { recorder.recordURL($0) }
            ),
            nowProvider: { fixedNow }
        )
        let ctx = PluginContext(
            pluginID: CalendarPlugin.pluginID,
            grantedCapabilities: [.pasteboardWrite],
            optionalGrantedCapabilities: [.calendarRead],
            kernelVersion: SemanticVersion(major: 1, minor: 0, patch: 0),
            services: PluginContextServices(pasteboard: pasteboard)
        )
        try await plugin.activate(context: ctx)

        // Render first to populate `meetingURLsByEventID` and `lastNextMeetingURL`.
        _ = await plugin.renderIslandWidget(widgetID: CalendarPlugin.widgetID, size: .canvas2x2, isCompartment: true, fieldValues: [:])

        // Event-scoped copy/join for an event with no meeting URL must NOT fall back to `ev-with-link`'s URL.
        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(pluginID: CalendarPlugin.pluginID, surfaceID: CalendarPlugin.widgetID, actionID: "calendar.copyMeetingLink.ev-no-link"),
            widgetID: CalendarPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(pluginID: CalendarPlugin.pluginID, surfaceID: CalendarPlugin.widgetID, actionID: "calendar.joinMeeting.ev-no-link"),
            widgetID: CalendarPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        XCTAssertTrue(pasteboard.copiedTexts.isEmpty, "Event without a meeting link must not copy another meeting's URL")
        XCTAssertTrue(recorder.urls.isEmpty, "Event without a meeting link must not open another meeting's URL")

        // Event-scoped action for an event that DOES have a link works normally.
        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(pluginID: CalendarPlugin.pluginID, surfaceID: CalendarPlugin.widgetID, actionID: "calendar.copyMeetingLink.ev-with-link"),
            widgetID: CalendarPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        XCTAssertEqual(pasteboard.copiedTexts, ["https://meet.example.com/design-sync"])

        // Unscoped next-meeting join still uses `lastNextMeetingURL`.
        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(pluginID: CalendarPlugin.pluginID, surfaceID: CalendarPlugin.widgetID, actionID: "calendar.joinMeeting"),
            widgetID: CalendarPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        XCTAssertEqual(recorder.urls.map(\.absoluteString), ["https://meet.example.com/design-sync"])
        await plugin.deactivate()
    }

    @MainActor
    func testCalendarMistShieldBlocksMeetingURLActionsAndCompactRenderPreservesMonthGridURLs() async throws {
        final class MistAndURLRecorder: @unchecked Sendable {
            private let lock = NSLock()
            private var _mist = false
            private var _urls: [URL] = []
            var isMist: Bool { lock.withLock { _mist } }
            var urls: [URL] { lock.withLock { _urls } }
            func setMist(_ enabled: Bool) { lock.withLock { _mist = enabled } }
            func recordURL(_ url: URL) { lock.withLock { _urls.append(url) } }
        }
        final class PasteboardCapture: @unchecked Sendable, PluginPasteboardBroker {
            private let lock = NSLock()
            private var texts: [String] = []
            var copiedTexts: [String] { lock.withLock { texts } }
            func readCurrentText() async -> String? { nil }
            func writeText(_ text: String, currentHostOnly: Bool) async -> Bool {
                lock.withLock { texts.append(text) }
                return true
            }
            func writePNGImage(_ pngData: Data, currentHostOnly: Bool) async -> Bool { false }
        }

        let fixedNow = Date(timeIntervalSince1970: 1_770_000_000)
        let futureEvent = CalendarAgendaItem(
            id: "ev-future-grid",
            title: "Next Week Review",
            startDate: fixedNow.addingTimeInterval(4 * 86_400),
            endDate: fixedNow.addingTimeInterval(4 * 86_400 + 3600),
            calendarTitle: "Work",
            meetingURLString: "https://meet.example.com/future-review"
        )
        let todayEvent = CalendarAgendaItem(
            id: "ev-today",
            title: "Today Standup",
            startDate: fixedNow.addingTimeInterval(15 * 60),
            endDate: fixedNow.addingTimeInterval(45 * 60),
            calendarTitle: "Work",
            meetingURLString: "https://meet.example.com/today-standup"
        )
        let recorder = MistAndURLRecorder()
        let pasteboard = PasteboardCapture()
        let plugin = CalendarPlugin(
            provider: MockCalendarEventProvider(state: .authorized, events: [todayEvent, futureEvent]),
            hostActions: CalendarPluginHostActions(
                isMistEnabled: { recorder.isMist },
                localize: { $0 },
                openURL: { recorder.recordURL($0) }
            ),
            nowProvider: { fixedNow }
        )
        let ctx = PluginContext(
            pluginID: CalendarPlugin.pluginID,
            grantedCapabilities: [.pasteboardWrite],
            optionalGrantedCapabilities: [.calendarRead],
            kernelVersion: SemanticVersion(major: 1, minor: 0, patch: 0),
            services: PluginContextServices(pasteboard: pasteboard)
        )
        try await plugin.activate(context: ctx)

        // 1. Month-grid render caches both today and future event URLs; subsequent compact render must NOT wipe the future URL.
        _ = await plugin.renderIslandWidget(widgetID: CalendarPlugin.widgetID, size: .canvas2x2, isCompartment: true, fieldValues: [:])
        _ = await plugin.renderIslandWidget(widgetID: CalendarPlugin.widgetID, size: .wide2x1, isCompartment: false, fieldValues: [:])
        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(pluginID: CalendarPlugin.pluginID, surfaceID: CalendarPlugin.widgetID, actionID: "calendar.copyMeetingLink.ev-future-grid"),
            widgetID: CalendarPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        XCTAssertEqual(pasteboard.copiedTexts, ["https://meet.example.com/future-review"])

        // 2. Enabling Mist Shield clears cached URLs on render and blocks both copy and join actions.
        recorder.setMist(true)
        _ = await plugin.renderIslandWidget(widgetID: CalendarPlugin.widgetID, size: .canvas2x2, isCompartment: true, fieldValues: [:])
        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(pluginID: CalendarPlugin.pluginID, surfaceID: CalendarPlugin.widgetID, actionID: "calendar.copyMeetingLink"),
            widgetID: CalendarPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(pluginID: CalendarPlugin.pluginID, surfaceID: CalendarPlugin.widgetID, actionID: "calendar.joinMeeting.ev-today"),
            widgetID: CalendarPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        XCTAssertEqual(pasteboard.copiedTexts.count, 1, "Mist Shield must block copying meeting links")
        XCTAssertTrue(recorder.urls.isEmpty, "Mist Shield must block opening meeting links")

        await plugin.deactivate()
    }
}
