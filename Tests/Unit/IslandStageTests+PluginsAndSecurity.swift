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
    func testIsland3Step2QuickNotePluginLifecyclePersistenceDeskExportAndMistShield() async throws {
        final class TestMistBox: @unchecked Sendable {
            private let lock = NSLock()
            private var value = false
            var isEnabled: Bool { lock.withLock { value } }
            func set(_ next: Bool) { lock.withLock { value = next } }
        }
        final class TestPasteboardBox: @unchecked Sendable, PluginPasteboardBroker {
            private let lock = NSLock()
            private var written: [String] = []
            var lastWritten: String? { lock.withLock { written.last } }
            func readCurrentText() async -> String? { nil }
            func writeText(_ text: String, currentHostOnly: Bool) async -> Bool {
                lock.withLock { written.append(text) }
                return true
            }
            func writePNGImage(_ pngData: Data, currentHostOnly: Bool) async -> Bool { false }
        }
        actor TestAssetBox: PluginAssetBroker {
            private(set) var savedTexts: [(text: String, alias: String?, tags: [String])] = []
            func query(_ filter: AssetQuery) async throws -> [WeaveAsset] { [] }
            func upsert(_ asset: WeaveAsset) async throws -> WeaveAsset { asset }
            func saveTextToDesk(_ text: String, alias: String?, tags: [String], triggerReturnFlight: Bool) async throws -> WeaveAsset {
                savedTexts.append((text, alias, tags))
                return WeaveAsset(
                    kind: .text,
                    scopes: [.deskResident],
                    payloadLocation: .inlineText(text),
                    plainText: text,
                    contentFingerprint: "note-\(savedTexts.count)"
                )
            }
            func saveManagedBlobToDesk(data: Data, fileExtension: String, kind: AssetKind, plainText: String?, alias: String?, tags: [String], triggerReturnFlight: Bool) async throws -> WeaveAsset {
                WeaveAsset(
                    kind: kind,
                    scopes: [.deskResident],
                    payloadLocation: .managedBlob(blobID: UUID(), fileExtension: fileExtension),
                    plainText: plainText,
                    contentFingerprint: "blob-\(data.count)"
                )
            }
            func readManagedBlob(id: UUID, fileExtension: String) async throws -> Data { Data() }
            func remove(ids: Set<UUID>) async throws {}
        }
        struct TestDataDirectoryBroker: PluginDataDirectoryBroker {
            let store: PluginDataStore
            let pluginID: String
            func readFile(relativePath: String) async throws -> Data {
                try await store.readFile(pluginID: pluginID, relativePath: relativePath)
            }
            func writeFile(_ data: Data, relativePath: String) async throws {
                try await store.writeFile(data, pluginID: pluginID, relativePath: relativePath)
            }
            func deleteFile(relativePath: String) async throws {
                try await store.deleteFile(pluginID: pluginID, relativePath: relativePath)
            }
            func listFiles() async throws -> [String] {
                try await store.listFiles(pluginID: pluginID)
            }
            func removeAllData() async throws {
                try await store.removeAllData(for: pluginID)
            }
        }

        let dataStore = PluginDataStore(mode: .ephemeral)
        let pasteboard = TestPasteboardBox()
        let assets = TestAssetBox()
        let mist = TestMistBox()

        let plugin = QuickNotePlugin(
            hostActions: QuickNotePluginHostActions(
                isMistEnabled: { mist.isEnabled },
                localize: { $0 }
            )
        )
        let services = PluginContextServices(
            assets: assets,
            pasteboard: pasteboard,
            dataDirectory: TestDataDirectoryBroker(store: dataStore, pluginID: QuickNotePlugin.pluginID)
        )
        let ctx = PluginContext(
            pluginID: QuickNotePlugin.pluginID,
            grantedCapabilities: [.assetStoreReadWrite, .pasteboardWrite],
            kernelVersion: SemanticVersion(major: 1, minor: 0, patch: 0),
            services: services
        )
        try await plugin.activate(context: ctx)

        // 1. Add notes via both button action and Return submit action
        let snap1 = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: QuickNotePlugin.pluginID,
                surfaceID: QuickNotePlugin.widgetID,
                actionID: "quicknote.add",
                fieldValues: ["draft": .string("Review Jade Island Step 2")]
            ),
            widgetID: QuickNotePlugin.widgetID,
            size: .wide2x1,
            isCompartment: false
        )
        XCTAssertNotNil(snap1)
        let snap2 = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: QuickNotePlugin.pluginID,
                surfaceID: QuickNotePlugin.widgetID,
                actionID: "submit:draft",
                fieldValues: ["draft": .string("Ship Quick Note & Calendar")]
            ),
            widgetID: QuickNotePlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        XCTAssertNotNil(snap2)
        let items = await plugin.currentItems()
        XCTAssertEqual(items.count, 2)
        XCTAssertEqual(items[0].text, "Ship Quick Note & Calendar")

        // 2. Toggle completion & verify persistence across fresh plugin activation
        let toggledID = items[1].id
        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: QuickNotePlugin.pluginID,
                surfaceID: QuickNotePlugin.widgetID,
                actionID: "toggle:note.\(toggledID.uuidString)"
            ),
            widgetID: QuickNotePlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        let reloadedPlugin = QuickNotePlugin()
        try await reloadedPlugin.activate(context: ctx)
        let reloadedItems = await reloadedPlugin.currentItems()
        XCTAssertEqual(reloadedItems.count, 2)
        XCTAssertEqual(reloadedItems.first(where: { $0.id == toggledID })?.isDone, true)

        // 3. Copy to pasteboard & Save to Desk export only active items when active items exist
        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: QuickNotePlugin.pluginID,
                surfaceID: QuickNotePlugin.widgetID,
                actionID: "quicknote.copy"
            ),
            widgetID: QuickNotePlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        XCTAssertEqual(pasteboard.lastWritten, "- Ship Quick Note & Calendar")

        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: QuickNotePlugin.pluginID,
                surfaceID: QuickNotePlugin.widgetID,
                actionID: "quicknote.saveToDesk"
            ),
            widgetID: QuickNotePlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        let savedToDesk = await assets.savedTexts
        XCTAssertEqual(savedToDesk.count, 1)
        XCTAssertEqual(savedToDesk.first?.text, "- Ship Quick Note & Calendar")
        XCTAssertEqual(savedToDesk.first?.tags, ["quick-note"])

        // 4. Clear completed items removes done entries cleanly
        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: QuickNotePlugin.pluginID,
                surfaceID: QuickNotePlugin.widgetID,
                actionID: "quicknote.clearDone"
            ),
            widgetID: QuickNotePlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        let afterClear = await plugin.currentItems()
        XCTAssertEqual(afterClear.count, 1)

        // 5. Mist Shield hides all note text, and diagnostics never leak raw note content
        mist.set(true)
        let mistSnapshot = await plugin.renderIslandWidget(
            widgetID: QuickNotePlugin.widgetID,
            size: .wide2x1,
            isCompartment: false,
            fieldValues: [:]
        )
        let mistEncoded = try String(data: JSONEncoder().encode(mistSnapshot), encoding: .utf8) ?? ""
        XCTAssertFalse(mistEncoded.contains("Ship Quick Note"))
        let diag = await plugin.diagnosticMetrics()
        XCTAssertEqual(diag["totalNotes"], "1")
        XCTAssertFalse(diag.values.joined(separator: " ").contains("Ship Quick Note"))

        await plugin.deactivate()
        await reloadedPlugin.deactivate()
    }

    func testYujianNoteDeckLayoutsPinTagParsingAndDelete() async throws {
        struct TestDataDirectoryBroker: PluginDataDirectoryBroker {
            let store: PluginDataStore
            let pluginID: String
            func readFile(relativePath: String) async throws -> Data {
                try await store.readFile(pluginID: pluginID, relativePath: relativePath)
            }
            func writeFile(_ data: Data, relativePath: String) async throws {
                try await store.writeFile(data, pluginID: pluginID, relativePath: relativePath)
            }
            func deleteFile(relativePath: String) async throws {
                try await store.deleteFile(pluginID: pluginID, relativePath: relativePath)
            }
            func listFiles() async throws -> [String] {
                try await store.listFiles(pluginID: pluginID)
            }
            func removeAllData() async throws {
                try await store.removeAllData(for: pluginID)
            }
        }

        let dataStore = PluginDataStore(mode: .ephemeral)
        let plugin = QuickNotePlugin()
        let services = PluginContextServices(
            dataDirectory: TestDataDirectoryBroker(store: dataStore, pluginID: QuickNotePlugin.pluginID)
        )
        let ctx = PluginContext(
            pluginID: QuickNotePlugin.pluginID,
            grantedCapabilities: [.assetStoreReadWrite, .pasteboardWrite],
            kernelVersion: SemanticVersion(major: 1, minor: 0, patch: 0),
            services: services
        )
        try await plugin.activate(context: ctx)

        // 1. Preview mode returns rich sample noteDeck when empty
        let previewSnap = await plugin.renderIslandWidget(
            widgetID: QuickNotePlugin.widgetID,
            size: .wide2x1,
            mode: .preview,
            isCompartment: false,
            fieldValues: [:]
        )
        guard case .noteDeck(_, let previewModel) = previewSnap.nodes.first else {
            return XCTFail("Expected .noteDeck node for Yujian preview")
        }
        XCTAssertEqual(previewModel.layout, .wide2x1)
        XCTAssertEqual(previewModel.status, .active)
        XCTAssertTrue(previewModel.isPreviewMode)
        XCTAssertEqual(previewModel.items.first?.isPinned, true)

        // 2. Add notes with inline #tags
        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: QuickNotePlugin.pluginID,
                surfaceID: QuickNotePlugin.widgetID,
                actionID: "quicknote.add",
                fieldValues: ["draft": .string("Refine Yujian deck #UI #Jade")]
            ),
            widgetID: QuickNotePlugin.widgetID,
            size: .canvas2x2,
            isCompartment: false
        )
        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: QuickNotePlugin.pluginID,
                surfaceID: QuickNotePlugin.widgetID,
                actionID: "quicknote.add",
                fieldValues: ["draft": .string("Ship DMG release #v1")]
            ),
            widgetID: QuickNotePlugin.widgetID,
            size: .canvas2x2,
            isCompartment: false
        )

        let itemsBeforePin = await plugin.currentItems()
        XCTAssertEqual(itemsBeforePin.count, 2)
        // Pin the older note so it rises to the top
        let olderID = itemsBeforePin[1].id
        let pinnedSnap = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: QuickNotePlugin.pluginID,
                surfaceID: QuickNotePlugin.widgetID,
                actionID: "quicknote.pin.\(olderID.uuidString)"
            ),
            widgetID: QuickNotePlugin.widgetID,
            size: .canvas2x2,
            isCompartment: false
        )
        guard case .noteDeck(_, let pinnedModel) = pinnedSnap?.nodes.first else {
            return XCTFail("Expected .noteDeck after pinning")
        }
        XCTAssertEqual(pinnedModel.pinnedCount, 1)
        XCTAssertEqual(pinnedModel.items.first?.id, olderID.uuidString)
        XCTAssertEqual(pinnedModel.items.first?.isPinned, true)
        XCTAssertEqual(pinnedModel.items.first?.text, "Refine Yujian deck")
        XCTAssertEqual(pinnedModel.items.first?.tags, ["UI", "Jade"])

        // 3. Delete single note
        let deletedSnap = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: QuickNotePlugin.pluginID,
                surfaceID: QuickNotePlugin.widgetID,
                actionID: "quicknote.delete.\(olderID.uuidString)"
            ),
            widgetID: QuickNotePlugin.widgetID,
            size: .small1x1,
            isCompartment: false
        )
        guard case .noteDeck(_, let compactModel) = deletedSnap?.nodes.first else {
            return XCTFail("Expected .noteDeck after deletion")
        }
        XCTAssertEqual(compactModel.layout, .compact1x1)
        XCTAssertEqual(compactModel.totalCount, 1)
        XCTAssertEqual(compactModel.pinnedCount, 0)

        await plugin.deactivate()
    }

    func testIsland3Step2CalendarPluginAuthorizationCountdownMistShieldAndStudioBento() async throws {
        final class TestMistBox: @unchecked Sendable {
            private let lock = NSLock()
            private var value = false
            var isEnabled: Bool { lock.withLock { value } }
            func set(_ next: Bool) { lock.withLock { value = next } }
        }
        final class TestPasteboardBox: @unchecked Sendable, PluginPasteboardBroker {
            private let lock = NSLock()
            private var written: [String] = []
            var lastWritten: String? { lock.withLock { written.last } }
            func readCurrentText() async -> String? { nil }
            func writeText(_ text: String, currentHostOnly: Bool) async -> Bool {
                lock.withLock { written.append(text) }
                return true
            }
            func writePNGImage(_ pngData: Data, currentHostOnly: Bool) async -> Bool { false }
        }

        let fixedNow = Date(timeIntervalSince1970: 1_796_280_000)
        let sampleEvents = [
            CalendarAgendaItem(
                id: "ev-1",
                title: "Liquid Jade Design Review",
                startDate: fixedNow.addingTimeInterval(15 * 60),
                endDate: fixedNow.addingTimeInterval(45 * 60),
                isAllDay: false,
                calendarTitle: "Work",
                location: "Studio A",
                meetingURLString: "https://meet.example.com/jade-review"
            ),
            CalendarAgendaItem(
                id: "ev-2",
                title: "Release Planning",
                startDate: fixedNow.addingTimeInterval(3 * 3600),
                endDate: fixedNow.addingTimeInterval(4 * 3600),
                isAllDay: false,
                calendarTitle: "Work"
            ),
            CalendarAgendaItem(
                id: "ev-all-day",
                title: "Sprint Milestone Day",
                startDate: fixedNow,
                endDate: fixedNow.addingTimeInterval(12 * 3600),
                isAllDay: true,
                calendarTitle: "Team"
            )
        ]

        let provider = MockCalendarEventProvider(state: .notDetermined, grantOnRequest: true, events: sampleEvents)
        let pasteboard = TestPasteboardBox()
        let mist = TestMistBox()
        let plugin = CalendarPlugin(
            provider: provider,
            hostActions: CalendarPluginHostActions(
                isMistEnabled: { mist.isEnabled },
                localize: { $0 }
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

        // 1. Unauthorized state passively renders explicit authorization button without touching events
        let unauthSnap = await plugin.renderIslandWidget(
            widgetID: CalendarPlugin.widgetID,
            size: .wide2x1,
            isCompartment: false,
            fieldValues: [:]
        )
        let unauthJSON = try String(data: JSONEncoder().encode(unauthSnap), encoding: .utf8) ?? ""
        XCTAssertTrue(unauthJSON.contains("calendar.authorize"))
        XCTAssertFalse(unauthJSON.contains("Liquid Jade Design Review"))

        // 2. Explicit user action requests access and renders upcoming agenda + meeting URL copy
        let rawAuthSnap = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: CalendarPlugin.pluginID,
                surfaceID: CalendarPlugin.widgetID,
                actionID: "calendar.authorize"
            ),
            widgetID: CalendarPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        let authSnap = try XCTUnwrap(rawAuthSnap)
        let authJSON = try String(data: JSONEncoder().encode(authSnap), encoding: .utf8) ?? ""
        XCTAssertTrue(authJSON.contains("Liquid Jade Design Review"))
        XCTAssertTrue(authJSON.contains("Release Planning"))
        XCTAssertTrue(authJSON.contains("calendar.copyMeetingLink"))

        // 3. Copy meeting link writes exact https URL to pasteboard
        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: CalendarPlugin.pluginID,
                surfaceID: CalendarPlugin.widgetID,
                actionID: "calendar.copyMeetingLink"
            ),
            widgetID: CalendarPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        XCTAssertEqual(pasteboard.lastWritten, "https://meet.example.com/jade-review")

        // 4. All-day toggle filters out all-day events cleanly
        await plugin.handleSettingChanged(key: "includeAllDayEvents", value: .bool(false))
        let noAllDaySnap = await plugin.renderIslandWidget(
            widgetID: CalendarPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true,
            fieldValues: [:]
        )
        let noAllDayJSON = try String(data: JSONEncoder().encode(noAllDaySnap), encoding: .utf8) ?? ""
        XCTAssertFalse(noAllDayJSON.contains("Sprint Milestone Day"))

        // 5. Mist Shield hides event titles/locations while preserving relative ETA + redacted diagnostics
        mist.set(true)
        let mistSnap = await plugin.renderIslandWidget(
            widgetID: CalendarPlugin.widgetID,
            size: .wide2x1,
            isCompartment: false,
            fieldValues: [:]
        )
        let mistJSON = try String(data: JSONEncoder().encode(mistSnap), encoding: .utf8) ?? ""
        XCTAssertFalse(mistJSON.contains("Liquid Jade Design Review"))
        XCTAssertFalse(mistJSON.contains("Studio A"))
        let diag = await plugin.diagnosticMetrics()
        XCTAssertEqual(diag["authorizationState"], "authorized")
        XCTAssertFalse(diag.values.joined(separator: " ").contains("Liquid Jade"))

        // 6. 3-widget Studio Bento (`QuickNote 2×1 + Calendar 1×1 + Flow 2×1`) packs horizontally into 4 cols × 2 rows within iPhone bounds
        let studioSolution = IslandBentoGridSolver.solve(
            widgets: [
                IslandWidgetPlacementConfig(widgetID: QuickNotePlugin.widgetID, pluginID: QuickNotePlugin.pluginID, enabled: true, size: .wide2x1, showInHub: true, showAsCompartment: true),
                IslandWidgetPlacementConfig(widgetID: CalendarPlugin.widgetID, pluginID: CalendarPlugin.pluginID, enabled: true, size: .small1x1, showInHub: true, showAsCompartment: true),
                IslandWidgetPlacementConfig(widgetID: "builtin.flow.quickRuns", pluginID: FlowPlugin.pluginID, enabled: true, size: .wide2x1, showInHub: true, showAsCompartment: false)
            ],
            maxCanvasWidth: 604
        )
        XCTAssertEqual(studioSolution.columnBudget, 3)
        XCTAssertEqual(studioSolution.usedRows, 2)
        XCTAssertEqual(studioSolution.occupiedCells, 5)
        XCTAssertTrue(studioSolution.overflowWidgetIDs.isEmpty)
        XCTAssertLessThanOrEqual(studioSolution.suggestedBodyWidth, 604)

        await plugin.deactivate()
    }

    func testYuelingCalendarAlmanacAdaptiveLayoutsAndInteractiveNavigation() async throws {
        final class ActionRecorder: @unchecked Sendable {
            private let lock = NSLock()
            private var openedURLs: [URL] = []
            private var openedCalendarCount = 0
            func recordURL(_ url: URL) { lock.withLock { openedURLs.append(url) } }
            func recordOpenCalendar() { lock.withLock { openedCalendarCount += 1 } }
            var urls: [URL] { lock.withLock { openedURLs } }
            var calendarOpens: Int { lock.withLock { openedCalendarCount } }
        }
        final class PasteboardCapture: @unchecked Sendable, PluginPasteboardBroker {
            private let lock = NSLock()
            private var copied: [String] = []
            var lastCopied: String? { lock.withLock { copied.last } }
            func readCurrentText() async -> String? { nil }
            func writeText(_ text: String, currentHostOnly: Bool) async -> Bool {
                lock.withLock { copied.append(text) }
                return true
            }
            func writePNGImage(_ pngData: Data, currentHostOnly: Bool) async -> Bool { false }
        }

        // Fixed UTC calendar on 2026-12-12 10:15 UTC
        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = TimeZone(secondsFromGMT: 0)!
        utcCal.firstWeekday = 2
        let fixedNow = try XCTUnwrap(utcCal.date(from: DateComponents(year: 2026, month: 12, day: 12, hour: 10, minute: 15)))
        let dec15Start = try XCTUnwrap(utcCal.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 14, minute: 0)))
        let jan05Start = try XCTUnwrap(utcCal.date(from: DateComponents(year: 2027, month: 1, day: 5, hour: 9, minute: 30)))

        // 1. CalendarAlmanac pure-Foundation math checks
        let decGrid = CalendarAlmanac.monthGrid(containing: fixedNow, calendar: utcCal)
        XCTAssertTrue(decGrid.dayStarts.count == 35 || decGrid.dayStarts.count == 42)
        XCTAssertEqual(CalendarAlmanac.dayKey(for: fixedNow, calendar: utcCal), "2026-12-12")
        XCTAssertNotNil(CalendarAlmanac.date(fromDayKey: "2026-12-15", calendar: utcCal))
        XCTAssertNil(CalendarAlmanac.date(fromDayKey: "2026-02-31", calendar: utcCal))
        let lunarTitle = CalendarAlmanac.lunarMonthDay(for: fixedNow, timeZone: utcCal.timeZone, includeGanZhiYear: true)
        XCTAssertTrue(lunarTitle.contains("年 · "))

        let events = [
            CalendarAgendaItem(
                id: "ev-ongoing",
                title: "Ongoing Sync",
                startDate: fixedNow.addingTimeInterval(-15 * 60),
                endDate: fixedNow.addingTimeInterval(30 * 60),
                isAllDay: false,
                calendarTitle: "Studio",
                location: "Room B",
                meetingURLString: "https://meet.example.com/ongoing",
                calendarColorHex: "#57B89A"
            ),
            CalendarAgendaItem(
                id: "ev-later",
                title: "Architecture Review",
                startDate: fixedNow.addingTimeInterval(2 * 3600),
                endDate: fixedNow.addingTimeInterval(3 * 3600),
                isAllDay: false,
                calendarTitle: "Eng",
                meetingURLString: "https://meet.example.com/arch",
                calendarColorHex: "#6FA3D8"
            ),
            CalendarAgendaItem(
                id: "ev-dec15",
                title: "Design Critique",
                startDate: dec15Start,
                endDate: dec15Start.addingTimeInterval(3600),
                isAllDay: false,
                calendarTitle: "Design",
                meetingURLString: "https://meet.example.com/dec15",
                calendarColorHex: "#E2BC72"
            ),
            CalendarAgendaItem(
                id: "ev-jan05",
                title: "New Year Kickoff",
                startDate: jan05Start,
                endDate: jan05Start.addingTimeInterval(3600),
                isAllDay: false,
                calendarTitle: "Company",
                calendarColorHex: "#D97B72"
            )
        ]

        let provider = MockCalendarEventProvider(state: .authorized, events: events)
        let recorder = ActionRecorder()
        let pasteboard = PasteboardCapture()
        let frozenCal = utcCal
        let plugin = CalendarPlugin(
            provider: provider,
            hostActions: CalendarPluginHostActions(
                isMistEnabled: { false },
                localize: { key in
                    switch key {
                    case "calendar.widget.title": return "月令"
                    case "calendar.action.today": return "今天"
                    case "calendar.badge.now": return "进行中"
                    default: return key
                    }
                },
                openURL: { recorder.recordURL($0) },
                openCalendarApp: { recorder.recordOpenCalendar() }
            ),
            nowProvider: { fixedNow },
            calendarProvider: { frozenCal }
        )
        let ctx = PluginContext(
            pluginID: CalendarPlugin.pluginID,
            grantedCapabilities: [.pasteboardWrite],
            optionalGrantedCapabilities: [.calendarRead],
            kernelVersion: SemanticVersion(major: 1, minor: 0, patch: 0),
            services: PluginContextServices(pasteboard: pasteboard)
        )
        try await plugin.activate(context: ctx)

        // 2. Five adaptive footprints map to 5 distinct JadeCalendarDeckLayout values with tailored payloads
        let snap1x1 = await plugin.renderIslandWidget(widgetID: CalendarPlugin.widgetID, size: .small1x1, isCompartment: false, fieldValues: [:])
        let snap2x1 = await plugin.renderIslandWidget(widgetID: CalendarPlugin.widgetID, size: .wide2x1, isCompartment: false, fieldValues: [:])
        let snap1x2 = await plugin.renderIslandWidget(widgetID: CalendarPlugin.widgetID, size: .tall1x2, isCompartment: false, fieldValues: [:])
        let snap2x2 = await plugin.renderIslandWidget(widgetID: CalendarPlugin.widgetID, size: .canvas2x2, isCompartment: false, fieldValues: [:])
        let snapComp = await plugin.renderIslandWidget(widgetID: CalendarPlugin.widgetID, size: .canvas2x2, isCompartment: true, fieldValues: [:])

        guard case .calendarDeck(_, let m1x1) = snap1x1.nodes.first,
              case .calendarDeck(_, let m2x1) = snap2x1.nodes.first,
              case .calendarDeck(_, let m1x2) = snap1x2.nodes.first,
              case .calendarDeck(_, let m2x2) = snap2x2.nodes.first,
              case .calendarDeck(_, let mComp) = snapComp.nodes.first else {
            return XCTFail("Expected single .calendarDeck node across all 5 Yueling footprints")
        }

        XCTAssertEqual(m1x1.layout, .compact1x1)
        XCTAssertEqual(m2x1.layout, .wide2x1)
        XCTAssertEqual(m1x2.layout, .tall1x2)
        XCTAssertEqual(m2x2.layout, .canvas2x2)
        XCTAssertEqual(mComp.layout, .compartment)

        XCTAssertTrue(m1x1.dayCells.isEmpty)
        XCTAssertTrue(m2x1.dayCells.isEmpty)
        XCTAssertFalse(m1x2.dayCells.isEmpty)
        XCTAssertFalse(m2x2.dayCells.isEmpty)
        XCTAssertFalse(mComp.dayCells.isEmpty)
        XCTAssertEqual(mComp.spotlightEvent?.id, "ev-ongoing")
        XCTAssertEqual(mComp.spotlightEvent?.isOngoing, true)
        XCTAssertNotNil(mComp.spotlightEvent?.progress)
        XCTAssertNotNil(mComp.lunarSubtitle)
        XCTAssertEqual(mComp.dayCells.first(where: { $0.id == "2026-12-15" })?.dotHexes, ["#E2BC72"])

        // 3. Clicking Dec 15 selects that day and scopes events to Dec 15
        let dec15Snap = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(pluginID: CalendarPlugin.pluginID, surfaceID: CalendarPlugin.widgetID, actionID: "calendar.selectDay.2026-12-15"),
            widgetID: CalendarPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        guard case .calendarDeck(_, let dec15Model) = dec15Snap?.nodes.first else {
            return XCTFail("Expected .calendarDeck after selecting Dec 15")
        }
        XCTAssertFalse(dec15Model.isViewingToday)
        XCTAssertEqual(dec15Model.events.map(\.id), ["ev-dec15"])

        // 4. Per-event joinMeeting + copyMeetingLink + openCalendarApp host actions
        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(pluginID: CalendarPlugin.pluginID, surfaceID: CalendarPlugin.widgetID, actionID: "calendar.joinMeeting.ev-dec15"),
            widgetID: CalendarPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        XCTAssertEqual(recorder.urls.last?.absoluteString, "https://meet.example.com/dec15")

        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(pluginID: CalendarPlugin.pluginID, surfaceID: CalendarPlugin.widgetID, actionID: "calendar.copyMeetingLink.ev-later"),
            widgetID: CalendarPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        XCTAssertEqual(pasteboard.lastCopied, "https://meet.example.com/arch")

        _ = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(pluginID: CalendarPlugin.pluginID, surfaceID: CalendarPlugin.widgetID, actionID: "calendar.openCalendarApp"),
            widgetID: CalendarPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        XCTAssertEqual(recorder.calendarOpens, 1)

        // 5. Next month shifts to Jan 2027 (dots on Jan 5), goToday snaps back to Dec 12
        let janSnap = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(pluginID: CalendarPlugin.pluginID, surfaceID: CalendarPlugin.widgetID, actionID: "calendar.nextMonth"),
            widgetID: CalendarPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        guard case .calendarDeck(_, let janModel) = janSnap?.nodes.first else {
            return XCTFail("Expected .calendarDeck for Jan 2027")
        }
        XCTAssertTrue(janModel.monthTitle.contains("2027"))
        XCTAssertEqual(janModel.dayCells.first(where: { $0.id == "2027-01-05" })?.dotHexes, ["#D97B72"])

        let backTodaySnap = await plugin.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(pluginID: CalendarPlugin.pluginID, surfaceID: CalendarPlugin.widgetID, actionID: "calendar.goToday"),
            widgetID: CalendarPlugin.widgetID,
            size: .canvas2x2,
            isCompartment: true
        )
        guard case .calendarDeck(_, let backTodayModel) = backTodaySnap?.nodes.first else {
            return XCTFail("Expected .calendarDeck after goToday")
        }
        XCTAssertTrue(backTodayModel.isViewingToday)

        // 6. Toggle showLunarDate hides lunar subtitle cleanly
        await plugin.handleSettingChanged(key: "showLunarDate", value: .bool(false))
        let noLunarSnap = await plugin.renderIslandWidget(widgetID: CalendarPlugin.widgetID, size: .canvas2x2, isCompartment: true, fieldValues: [:])
        guard case .calendarDeck(_, let noLunarModel) = noLunarSnap.nodes.first else {
            return XCTFail("Expected .calendarDeck with lunar off")
        }
        XCTAssertNil(noLunarModel.lunarSubtitle)

        await plugin.deactivate()
    }

    func testYuelingAuthorizeActionFallsBackToSystemSettingsWhenTCCRemainsNotDetermined() async throws {
        final class StalledNotDeterminedCalendarProvider: CalendarEventProviding {
            func authorizationState() async -> CalendarAuthorizationState { .notDetermined }
            func requestAccess() async -> CalendarAuthorizationState { .notDetermined }
            func fetchEvents(from startDate: Date, to endDate: Date, includeAllDay: Bool) async -> [CalendarAgendaItem] { [] }
        }
        final class SpyPermissionBroker: @unchecked Sendable, PluginPermissionBroker {
            private let lock = NSLock()
            private var opened: [OSPermissionKind] = []
            var openedPermissions: [OSPermissionKind] { lock.withLock { opened } }

            func status(for permission: OSPermissionKind) async -> PermissionState { .notDetermined }
            func requestExplicitAccess(for permission: OSPermissionKind) async -> Bool { false }
            func openSystemSettings(for permission: OSPermissionKind) async {
                lock.withLock { opened.append(permission) }
            }
        }

        let permissions = SpyPermissionBroker()
        let plugin = CalendarPlugin(
            provider: StalledNotDeterminedCalendarProvider(),
            hostActions: CalendarPluginHostActions(localize: { $0 })
        )
        let ctx = PluginContext(
            pluginID: CalendarPlugin.pluginID,
            grantedCapabilities: [.pasteboardWrite],
            optionalGrantedCapabilities: [.calendarRead],
            kernelVersion: SemanticVersion(major: 1, minor: 0, patch: 0),
            services: PluginContextServices(permissions: permissions)
        )
        try await plugin.activate(context: ctx)

        // Dispatch through protocol existential to guarantee signature fidelity (see HANDOFF).
        let contributor: any IslandWidgetContributing = plugin
        let snap = await contributor.handleIslandWidgetAction(
            JadeDeclarativeActionEvent(
                pluginID: CalendarPlugin.pluginID,
                surfaceID: CalendarPlugin.widgetID,
                actionID: "calendar.authorize"
            ),
            widgetID: CalendarPlugin.widgetID,
            size: .small1x1,
            isCompartment: false
        )
        XCTAssertNotNil(snap)
        XCTAssertEqual(permissions.openedPermissions, [.calendars])

        // Verify Hardened Runtime entitlements plist includes the Calendar TCC entitlement.
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let entitlementsURL = repoRoot.appendingPathComponent("WeavePivot/Resources/WeavePivot.entitlements")
        let plistData = try Data(contentsOf: entitlementsURL)
        let plist = try XCTUnwrap(
            try PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any]
        )
        XCTAssertEqual(plist["com.apple.security.personal-information.calendars"] as? Bool, true)

        await plugin.deactivate()
    }

    @MainActor
    func renderInteractivePillCGImage<V: View>(
        _ content: V,
        size explicitSize: CGSize? = nil,
        scale: CGFloat = 1
    ) -> CGImage? {
        _ = NSApplication.shared
        let host = NSHostingView(
            rootView: content
                .transaction {
                    $0.animation = nil
                    $0.disablesAnimations = true
                }
        )
        let fitting = host.fittingSize
        let size = explicitSize ?? CGSize(width: max(1, ceil(fitting.width)), height: max(1, ceil(fitting.height)))
        host.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.orderOut(nil) }
        host.layoutSubtreeIfNeeded()
        window.displayIfNeeded()

        let effectiveScale = max(1, scale)
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: max(1, Int((size.width * effectiveScale).rounded())),
            pixelsHigh: max(1, Int((size.height * effectiveScale).rounded())),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            return nil
        }
        rep.size = size
        host.cacheDisplay(in: host.bounds, to: rep)
        return rep.cgImage
    }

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
        XCTAssertTrue(wideJSON.contains("quicknote.composer"), "wide2x1 should render composer HStack")
        XCTAssertFalse(smallJSON.contains("quicknote.composer"), "small1x1 should render compact single input without wide composer row")
        XCTAssertTrue(canvasJSON.contains("quicknote.footer"), "canvas2x2 should render footer action bar")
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
    func testPointerSamplingPolicyStaysIdleOnPlainMouseDownAndDormantScrollMonitorsDetach() async throws {
        // 1. Plain mouse down without drag pasteboard change stays at 8Hz idle; drag change elevates to 60Hz.
        XCTAssertEqual(
            PointerSamplingPolicy.interval(
                nearTopEdge: false,
                islandVisible: false,
                primaryButtonDown: true,
                dragChangedDuringPress: false
            ),
            PointerSamplingPolicy.idleInterval
        )
        XCTAssertEqual(
            PointerSamplingPolicy.interval(
                nearTopEdge: false,
                islandVisible: false,
                primaryButtonDown: true,
                dragChangedDuringPress: true
            ),
            PointerSamplingPolicy.activeInterval
        )

        // 2. Dormant scroll monitors do not stay attached away from top edge, and stale .drag pasteboard
        //    never activates floating pouch on a plain left-mouse press + shake.
        let dragBoard = NSPasteboard.withUniqueName()
        defer { dragBoard.releaseGlobally() }
        dragBoard.clearContents()
        dragBoard.setString("file:///tmp/stale-file.txt", forType: .fileURL)

        let host = IslandStageHost(
            haptics: SilentTestHaptics(),
            localize: { $0 },
            onOpenHub: {},
            onOpenSettings: {},
            dragPasteboard: dragBoard
        )
        var prefs = IslandPreferences.defaults
        prefs.cursorShakePouchEnabled = true
        host.applyIslandPreferences(prefs)
        host.liveMonitoringEnabled = true
        host.installDormantClickMonitorIfNeeded()
        defer { host.shutDown() }

        let screenFrame = host.layout.screenFrame
        let midX = screenFrame.midX
        let awayY = max(screenFrame.minY + 10, screenFrame.maxY - 240)
        let topY = screenFrame.maxY - 20

        // Away from top edge: dormant scroll monitors stay detached.
        host.handlePointerSnapshot(PointerSnapshot(
            time: 1.0,
            location: CGPoint(x: midX - 200, y: awayY),
            primaryButtonDown: false,
            dragPasteboardChangeCount: dragBoard.changeCount
        ))
        XCTAssertFalse(host.hasActiveDormantScrollMonitors)

        // Plain mouse down + shake with pre-existing (stale) drag pasteboard count must NOT open pouch.
        let staleCount = dragBoard.changeCount
        for step in 0..<8 {
            let x = step % 2 == 0 ? midX - 90 : midX + 90
            host.handlePointerSnapshot(PointerSnapshot(
                time: 2.0 + Double(step) * 0.04,
                location: CGPoint(x: x, y: awayY),
                primaryButtonDown: true,
                dragPasteboardChangeCount: staleCount
            ))
        }
        XCTAssertFalse(host.isFloatingPouchVisible, "Stale .drag pasteboard without changeCount bump must not trigger pouch")
        XCTAssertFalse(host.isActiveExternalFileDrag)

        // Moving near top edge attaches dormant scroll monitors; retreating detaches them cleanly.
        host.handlePointerSnapshot(PointerSnapshot(
            time: 3.0,
            location: CGPoint(x: midX, y: topY),
            primaryButtonDown: false,
            dragPasteboardChangeCount: staleCount
        ))
        XCTAssertTrue(host.hasActiveDormantScrollMonitors)

        host.handlePointerSnapshot(PointerSnapshot(
            time: 3.2,
            location: CGPoint(x: midX - 200, y: awayY),
            primaryButtonDown: false,
            dragPasteboardChangeCount: staleCount
        ))
        XCTAssertFalse(host.hasActiveDormantScrollMonitors)
    }

    @MainActor
    func testWeftShareDismissRestoresOwnershipStagesManagedMediaAndMistMenuAndMultiDrag() async throws {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("weavepivot-weftshare-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        // 1. makeSharingItems stages full file URL in persistent mode and stays memory-safe in memoryOnly mode.
        let persistentRepo = try SQLiteAssetRepository(
            mode: .persistent(databaseURL: directory.appendingPathComponent("clip.sqlite")),
            blobStore: ManagedBlobStore(mode: .persistent(rootURL: directory.appendingPathComponent("blobs", isDirectory: true)))
        )
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let store = ClipboardStore(
            repository: persistentRepo,
            broker: PasteboardBroker(board: board)
        )
        let persistentStagingDir = store.dragStagingDirectory
        defer { try? FileManager.default.removeItem(at: persistentStagingDir) }
        let mp4Bytes = Data([0x00, 0x00, 0x00, 0x18, 0x66, 0x74, 0x79, 0x70, 0x6D, 0x70, 0x34, 0x32])
        let mp4Published = try await persistentRepo.publishManagedAssets([
            .init(
                asset: WeaveAsset(
                    kind: .file,
                    scopes: [.clipboardHistory],
                    payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "mp4"),
                    contentFingerprint: "share-mp4",
                    byteCount: Int64(mp4Bytes.count)
                ),
                title: "recording.mp4",
                searchText: "recording.mp4",
                blobData: mp4Bytes
            )
        ])
        let mp4Asset = try XCTUnwrap(mp4Published.first)

        let sharedPersistent = await store.makeSharingItems(for: mp4Asset)
        let sharedURL = try XCTUnwrap(sharedPersistent.first as? URL)
        XCTAssertEqual(try Data(contentsOf: sharedURL), mp4Bytes)

        store.setMistEnabled(true)
        let maskedShare = await store.makeSharingItems(for: mp4Asset)
        XCTAssertTrue(maskedShare.isEmpty)
        store.setMistEnabled(false)
        await persistentRepo.close()

        // Memory-only mode must NOT stage files onto disk for managed image or mp4.
        let memRepo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let memStore = ClipboardStore(repository: memRepo, broker: PasteboardBroker(board: board))
        let memStagingDir = memStore.dragStagingDirectory
        defer { try? FileManager.default.removeItem(at: memStagingDir) }
        let ctx = try XCTUnwrap(CGContext(
            data: nil, width: 20, height: 16, bitsPerComponent: 8, bytesPerRow: 20 * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        let cgImg = try XCTUnwrap(ctx.makeImage())
        let pngOut = NSMutableData()
        let dest = try XCTUnwrap(CGImageDestinationCreateWithData(pngOut, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(dest, cgImg, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        let memPublished = try await memRepo.publishManagedAssets([
            .init(
                asset: WeaveAsset(
                    kind: .image,
                    scopes: [.clipboardHistory],
                    payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "png"),
                    contentFingerprint: "mem-share-png",
                    byteCount: Int64(pngOut.length)
                ),
                title: "mem.png",
                searchText: "mem.png",
                blobData: pngOut as Data
            )
        ])
        let memImgAsset = try XCTUnwrap(memPublished.first)
        let memItems = await memStore.makeSharingItems(for: memImgAsset)
        XCTAssertTrue(memItems.first is NSImage)
        XCTAssertTrue((try? FileManager.default.contentsOfDirectory(atPath: memStagingDir.path))?.isEmpty ?? true)
        await memRepo.close()

        // 2. Mist Shield hides copyPath and share from WeaveWeft card context menu.
        let host = WeaveWeftHost(haptics: SilentTestHaptics())
        host.reveal(openSearch: false, ignoreFullScreenCheck: true)
        host.install(liveMonitoring: true)
        defer { host.shutDown() }

        let externalAsset = WeaveAsset(
            kind: .file,
            scopes: [.deskResident],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/tmp/doc.txt"),
            contentFingerprint: "ctx-ext"
        )
        host.setMistEnabled(true)
        let mistMenuIDs = host.contextMenuEntries(for: externalAsset).map(\.id)
        XCTAssertFalse(mistMenuIDs.contains(where: { $0.contains("weft.action.copyPath") || $0.contains("weft.action.share") }))
        host.setMistEnabled(false)
        let normalMenuIDs = host.contextMenuEntries(for: externalAsset).map(\.id)
        XCTAssertTrue(normalMenuIDs.contains(where: { $0.contains("weft.action.copyPath") }))
        XCTAssertTrue(normalMenuIDs.contains(where: { $0.contains("weft.action.share") }))

        // 3. Multi-selection outbound drag skips missing item instead of aborting entire batch.
        let existingAsset = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("valid item"),
            contentFingerprint: "multi-valid"
        )
        let missingAsset = WeaveAsset(
            kind: .file,
            scopes: [.clipboardHistory],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/tmp/does-not-exist-\(UUID().uuidString).txt"),
            contentFingerprint: "multi-missing"
        )
        host.prepareDragItems = { asset in
            if asset.id == missingAsset.id { return [] }
            let item = NSPasteboardItem()
            item.setString("valid item", forType: .string)
            return [item]
        }
        let dropHost = try XCTUnwrap(host.dropHostView)
        let batchItems = await dropHost.prepareDragItems?([missingAsset, existingAsset]) ?? []
        XCTAssertEqual(batchItems.count, 1)

        // 4. WeaveWeftSharingSession dismissal restores keyboard ownership & pointer state.
        let panel = try XCTUnwrap(host.panel)
        panel.holdsKey = true
        host.sharingSession = WeaveWeftSharingSession(items: ["hello"]) { [weak host] session in
            guard let host, host.sharingSession === session else { return }
            host.sharingSession = nil
            host.syncPanelKeyboardOwnership()
            if host.isRevealed {
                host.handlePointerSample(location: NSEvent.mouseLocation, insideIslandZone: false)
            }
        }
        host.sharingSession?.close()
        try await Task.sleep(for: .milliseconds(40))
        XCTAssertNil(host.sharingSession)
        XCTAssertFalse(panel.holdsKey)
    }

    @MainActor
    func testShellWindowControllerDragYieldMonitorsFollowHubVisibilityAndCheckEventWindow() throws {
        let controller = ApplicationController(automated: true)
        controller.currentUserSettings.general.autoYieldHubOnExternalDrag = true
        controller.windows.allowsMonitorsWhenAutomated = true
        defer { controller.windows.shutDown() }

        // Hub closed initially -> zero monitors attached.
        controller.windows.applyGeneralWindowPreferences(controller.currentUserSettings.general)
        XCTAssertFalse(controller.windows.hasActiveDragYieldMonitors)

        // Show Hub -> monitors attach.
        controller.windows.showHub(activate: false)
        let hub = try XCTUnwrap(controller.windows.hub)
        XCTAssertTrue(hub.isVisible)
        XCTAssertTrue(controller.windows.hasActiveDragYieldMonitors)

        // Left-mouse-down targeting a different window (Settings/other) must NOT yield Hub even inside Hub frame.
        let foreignWindow = NSWindow(
            contentRect: hub.frame,
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        foreignWindow.isReleasedWhenClosed = false
        defer { foreignWindow.orderOut(nil) }

        let foreignMouseDown = try XCTUnwrap(NSEvent.mouseEvent(
            with: .leftMouseDown,
            location: CGPoint(x: hub.frame.midX, y: hub.frame.midY),
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: foreignWindow.windowNumber,
            context: nil,
            eventNumber: 1,
            clickCount: 1,
            pressure: 1
        ))
        controller.windows.handleDragMonitorEvent(foreignMouseDown)
        let dragOutside = try XCTUnwrap(NSEvent.mouseEvent(
            with: .leftMouseDragged,
            location: CGPoint(x: hub.frame.maxX + 100, y: hub.frame.midY),
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: foreignWindow.windowNumber,
            context: nil,
            eventNumber: 2,
            clickCount: 1,
            pressure: 1
        ))
        controller.windows.handleDragMonitorEvent(dragOutside)
        XCTAssertFalse(controller.windows.isHubYieldedForExternalDrag)

        // Close Hub -> monitors tear down immediately.
        controller.windows.closeHub()
        XCTAssertFalse(controller.windows.hasActiveDragYieldMonitors)
    }

    @MainActor
    func testIslandShelfMakeDraggingItemBlockedWhenMistEnabled() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("weavepivot-shelf-mist-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let tempFile = dir.appendingPathComponent("secret.txt")
        try Data("confidential".utf8).write(to: tempFile)

        let dragBoard = NSPasteboard.withUniqueName()
        defer { dragBoard.releaseGlobally() }
        let host = IslandStageHost(
            haptics: SilentTestHaptics(),
            localize: { $0 },
            onOpenHub: {},
            onOpenSettings: {},
            dragPasteboard: dragBoard
        )
        defer { host.shutDown() }

        let thumbImg = NSImage(size: NSSize(width: 16, height: 16))
        thumbImg.lockFocus()
        NSColor.systemTeal.setFill()
        NSBezierPath(rect: NSRect(x: 0, y: 0, width: 16, height: 16)).fill()
        thumbImg.unlockFocus()

        let fileItem = IslandShelfItem(
            id: "shelf-file",
            kind: .file,
            title: "secret.txt",
            subtitle: "12 B",
            filePath: tempFile.path
        )
        let imageItem = IslandShelfItem(
            id: "shelf-image",
            kind: .image,
            title: "snap.png",
            subtitle: "16x16"
        )
        let linkItem = IslandShelfItem(
            id: "shelf-link",
            kind: .link,
            title: "Internal Portal",
            subtitle: "https",
            previewText: "https://primordialweave.dev/internal"
        )
        let textItem = IslandShelfItem(
            id: "shelf-text",
            kind: .text,
            title: "Secret Note",
            subtitle: "Text",
            previewText: "Top secret payload"
        )
        host.shelfThumbnails[imageItem.id] = thumbImg

        let sourceView = NSView(frame: NSRect(x: 0, y: 0, width: 120, height: 120))
        XCTAssertNotNil(host.makeDraggingItem(for: fileItem, in: sourceView))
        XCTAssertNotNil(host.makeDraggingItem(for: imageItem, in: sourceView))
        XCTAssertNotNil(host.makeDraggingItem(for: linkItem, in: sourceView))
        XCTAssertNotNil(host.makeDraggingItem(for: textItem, in: sourceView))

        host.setMistEnabled(true)
        XCTAssertNil(host.makeDraggingItem(for: fileItem, in: sourceView))
        XCTAssertNil(host.makeDraggingItem(for: imageItem, in: sourceView))
        XCTAssertNil(host.makeDraggingItem(for: linkItem, in: sourceView))
        XCTAssertNil(host.makeDraggingItem(for: textItem, in: sourceView))
    }

    @MainActor
    func testWeaveWeftDoubleClickLinkEnforcesNonEmptyHostWhitelist() {
        let host = WeaveWeftHost()
        defer { host.shutDown() }

        var openedURLs: [URL] = []
        var openedInHubIDs: [UUID] = []
        host.openExternalURL = { openedURLs.append($0) }
        host.onOpenInHub = { openedInHubIDs.append($0.id) }

        let invalidPayloads = [
            "https://",
            "http:///etc/passwd",
            "https://:8080",
            "file:///etc/passwd",
            "javascript:alert(1)"
        ]
        for (idx, payload) in invalidPayloads.enumerated() {
            let badAsset = WeaveAsset(
                kind: .link,
                scopes: [.clipboardHistory],
                payloadLocation: .inlineText(payload),
                contentFingerprint: "bad-link-\(idx)"
            )
            host.handleCardDoubleClick(badAsset)
            XCTAssertTrue(openedURLs.isEmpty, "Hostless or disallowed URL '\(payload)' must not open externally")
            XCTAssertEqual(openedInHubIDs.last, badAsset.id)
        }

        let validAsset = WeaveAsset(
            kind: .link,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("  https://primordialweave.dev/path  "),
            contentFingerprint: "good-link"
        )
        host.handleCardDoubleClick(validAsset)
        XCTAssertEqual(openedURLs, [URL(string: "https://primordialweave.dev/path")!])
        XCTAssertEqual(openedInHubIDs.count, invalidPayloads.count)
    }

    func testSourceSymlinkResolutionUnifiedAcrossWeftThumbnailAndWindowPolicy() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("weavepivot-symlink-policy-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let targetSwift = dir.appendingPathComponent("target.swift")
        let swiftContent = "struct SymlinkPreview { let value = 42 }\n"
        try Data(swiftContent.utf8).write(to: targetSwift)
        let swiftSymlink = dir.appendingPathComponent("current.swift")
        try FileManager.default.createSymbolicLink(at: swiftSymlink, withDestinationURL: targetSwift)

        // Direct SourceFileReader rejects unresolved symlinks (TOCTOU protection),
        // while PathSafetyGuard.validateIncomingFileURL resolves final symlinks consistently across Weft/Thumbnail/AssetWindow.
        XCTAssertNil(SourceFileReader.readUTF8(at: swiftSymlink, byteLimit: 4096, allowPrefix: true))
        guard case .success(let resolvedSwift) = PathSafetyGuard.validateIncomingFileURL(swiftSymlink) else {
            return XCTFail("Expected PathSafetyGuard to resolve safe external symlink")
        }
        XCTAssertEqual(resolvedSwift.path, targetSwift.resolvingSymlinksInPath().path)
        XCTAssertEqual(SourceFileReader.readUTF8(at: resolvedSwift, byteLimit: 4096, allowPrefix: true), swiftContent)

        var tsData = Data(count: 4 * 188)
        for packetIndex in 0..<4 {
            let offset = packetIndex * 188
            tsData[offset] = 0x47
            tsData[offset + 3] = 0x10
        }
        let targetTS = dir.appendingPathComponent("video.ts")
        try tsData.write(to: targetTS)
        let tsSymlink = dir.appendingPathComponent("stream.ts")
        try FileManager.default.createSymbolicLink(at: tsSymlink, withDestinationURL: targetTS)

        XCTAssertFalse(SourceFileReader.isMPEGTransportStream(at: tsSymlink))
        guard case .success(let resolvedTS) = PathSafetyGuard.validateIncomingFileURL(tsSymlink) else {
            return XCTFail("Expected PathSafetyGuard to resolve safe TS symlink")
        }
        XCTAssertTrue(SourceFileReader.isMPEGTransportStream(at: resolvedTS))
    }

    @MainActor
    func testBelowIslandWidgetGalleryDetachedGeometryAndHitZones() throws {
        let screen = IslandScreenTop(
            displayID: 1,
            screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            visibleFrame: CGRect(x: 0, y: 0, width: 1512, height: 944),
            safeAreaTop: 38,
            auxLeft: CGRect(x: 0, y: 944, width: 646, height: 38),
            auxRight: CGRect(x: 866, y: 944, width: 646, height: 38)
        )
        let gridSolution = IslandBentoGridSolution(
            placements: [],
            usedColumns: 4,
            usedRows: 2,
            columnBudget: 4,
            occupiedCells: 8,
            suggestedBodyWidth: 628,
            gridHeight: 200
        )
        let normalLayout = try XCTUnwrap(
            IslandLayoutEngine.layout(
                state: .expanded,
                on: screen,
                expandedContent: .modularBento(solution: gridSolution, hasWidgetDrawer: false)
            )
        )
        let editingLayout = try XCTUnwrap(
            IslandLayoutEngine.layout(
                state: .expanded,
                on: screen,
                expandedContent: .modularBento(solution: gridSolution, hasWidgetDrawer: true)
            )
        )

        // Editing mode must NOT inflate the main Island notch shell height; it mounts a detached belowAccessoryRect.
        XCTAssertEqual(editingLayout.islandRect.height, normalLayout.islandRect.height, accuracy: 0.5)
        XCTAssertNil(normalLayout.belowAccessoryRect)
        guard let accessoryRect = editingLayout.belowAccessoryRect,
              let accessoryScreenRect = editingLayout.belowAccessoryScreenRect else {
            return XCTFail("Expected detached belowAccessoryRect in Bento edit mode")
        }
        XCTAssertEqual(
            accessoryRect.minY,
            editingLayout.islandRect.maxY + IslandExpandedContentMetrics.widgetDrawerGap,
            accuracy: 0.5
        )
        XCTAssertEqual(
            accessoryRect.height,
            IslandExpandedContentMetrics.widgetDrawerHeight,
            accuracy: 0.5
        )
        // Panel frame grows downward to host the detached card inside the same transparent NSPanel.
        XCTAssertGreaterThan(editingLayout.panelFrame.height, normalLayout.panelFrame.height)

        let accessoryCenter = CGPoint(x: accessoryScreenRect.midX, y: accessoryScreenRect.midY)
        XCTAssertTrue(editingLayout.containsInteractivePoint(accessoryCenter))
        XCTAssertTrue(editingLayout.containsInHoverZone(accessoryCenter, currentlyInside: true))
    }

    @MainActor
    func testMultiSizePreviewRenderingAndHostPluginGalleryGroupingAndCacheIsolation() async throws {
        // 1. Built-in plugins differentiate across all 4 sizes in .preview mode even with zero live data.
        final class EmptyCalendarProvider: CalendarEventProviding {
            func authorizationState() async -> CalendarAuthorizationState { .notDetermined }
            func requestAccess() async -> CalendarAuthorizationState { .notDetermined }
            func fetchEvents(from startDate: Date, to endDate: Date, includeAllDay: Bool) async -> [CalendarAgendaItem] { [] }
        }
        final class IdleMediaProvider: MediaControlProviding {
            func startObserving(onChange: @escaping @Sendable (MediaPlaybackSnapshot) -> Void) async {}
            func stopObserving() async {}
            func passiveAutomationState(preferredPlayer: MediaPlayerTarget?) async -> MediaAutomationState { .playerNotRunning }
            func currentSnapshot(preferredPlayer: MediaPlayerTarget?) async -> MediaPlaybackSnapshot { .idle }
            func perform(_ command: MediaTransportCommand, preferredPlayer: MediaPlayerTarget?) async -> MediaPlaybackSnapshot { .idle }
            func openPlayer(_ preferredPlayer: MediaPlayerTarget?) async {}
        }
        let calPlugin = CalendarPlugin(provider: EmptyCalendarProvider())
        let mediaPlugin = MediaControlPlugin(provider: IdleMediaProvider())
        let notePlugin = QuickNotePlugin()
        let blobStore = try ManagedBlobStore(mode: .memoryOnly)
        let flowRepo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobStore)
        let flowTasks = TaskEngine()
        let flowPlugin = FlowPlugin(
            runner: FlowPresetRunner(repository: flowRepo, taskEngine: flowTasks),
            orchestrator: WorkflowOrchestrator(
                repository: flowRepo,
                store: WorkflowPersistenceStore(mode: .ephemeral),
                taskEngine: flowTasks
            )
        )

        let cases: [(String, @Sendable (IslandWidgetSize) async -> JadeDeclarativeViewSnapshot)] = [
            ("calendar", { sz in
                await calPlugin.renderIslandWidget(widgetID: CalendarPlugin.widgetID, size: sz, mode: .preview, isCompartment: false, fieldValues: [:])
            }),
            ("media", { sz in
                await mediaPlugin.renderIslandWidget(widgetID: MediaControlPlugin.widgetID, size: sz, mode: .preview, isCompartment: false, fieldValues: [:])
            }),
            ("quicknote", { sz in
                await notePlugin.renderIslandWidget(widgetID: QuickNotePlugin.widgetID, size: sz, mode: .preview, isCompartment: false, fieldValues: [:])
            }),
            ("flow", { sz in
                await flowPlugin.renderIslandWidget(widgetID: "builtin.flow.quickRuns", size: sz, mode: .preview, isCompartment: false, fieldValues: [:])
            }),
        ]
        for (name, renderer) in cases {
            var encodedBySize: Set<String> = []
            for size in IslandWidgetSize.allCases {
                let snap = await renderer(size)
                XCTAssertFalse(snap.nodes.isEmpty, "\(name) \(size.rawValue) preview should not be empty")
                let json = String(decoding: try JSONEncoder().encode(snap), as: UTF8.self)
                encodedBySize.insert(json)
            }
            XCTAssertEqual(encodedBySize.count, 4, "\(name) should render distinct layouts for all 4 size families")
        }

        // QuickNote small1x1 must preserve ShellSmokeHarness contract (no quicknote.composer in 1x1).
        let noteSmall = await notePlugin.renderIslandWidget(
            widgetID: QuickNotePlugin.widgetID,
            size: .small1x1,
            mode: .preview,
            isCompartment: false,
            fieldValues: [:]
        )
        let noteSmallJSON = String(decoding: try JSONEncoder().encode(noteSmall), as: UTF8.self)
        XCTAssertFalse(noteSmallJSON.contains("quicknote.composer"))

        // 2. Host plugin grouping puts builtin.system first, auto-selects it on edit entry,
        //    and isolates live vs preview + per-size snapshot cache keys.
        let host = IslandStageHost(
            haptics: SilentTestHaptics(),
            localize: { key in
                key == "island.widget.plugin.system" ? "System" : key
            },
            onOpenHub: {},
            onOpenSettings: {}
        )
        defer { host.shutDown() }

        host.resolvePluginDisplayName = { pluginID in
            switch pluginID {
            case "builtin.system": return "System"
            case "builtin.calendar": return "Calendar"
            default: return pluginID
            }
        }
        host.onRenderIslandWidget = { _, widgetID, size, mode, isCompartment in
            JadeDeclarativeViewSnapshot(
                title: widgetID,
                subtitle: "\(size.rawValue)-\(mode.rawValue)-\(isCompartment)",
                iconName: "calendar",
                nodes: [.text(id: "t", content: "\(size.rawValue):\(mode.rawValue)", style: .caption)],
                revision: 1
            )
        }
        host.updateRegisteredIslandWidgets([
            IslandWidgetDescriptor(
                id: CalendarPlugin.widgetID,
                pluginID: CalendarPlugin.pluginID,
                displayNameKey: "calendar.widget.title",
                iconName: "calendar",
                supportedSizes: [.small1x1, .wide2x1, .tall1x2, .canvas2x2],
                defaultSize: .wide2x1
            )
        ])

        let groups = host.islandWidgetPluginGroups
        XCTAssertEqual(groups.map(\.id), ["builtin.system", CalendarPlugin.pluginID])
        XCTAssertEqual(groups.first?.displayName, "System")
        XCTAssertEqual(groups.first?.widgets.count, IslandSystemWidgetID.allCases.count)

        host.setBentoEditing(true)
        XCTAssertEqual(host.selectedGalleryPluginID, "builtin.system")

        host.selectGalleryPlugin(CalendarPlugin.pluginID)
        XCTAssertEqual(host.selectedGalleryPluginID, CalendarPlugin.pluginID)

        // Trigger both preview and live snapshot caches for distinct sizes and verify zero collision.
        host.refreshSingleGalleryPreviewSnapshot(
            descriptor: groups[1].widgets[0],
            size: .tall1x2
        )
        host.refreshSingleGalleryPreviewSnapshot(
            descriptor: groups[1].widgets[0],
            size: .small1x1
        )
        try await Task.sleep(for: .milliseconds(80))

        let previewTall = host.widgetSnapshot(
            widgetID: CalendarPlugin.widgetID,
            size: .tall1x2,
            mode: .preview,
            isCompartment: false
        )
        let previewSmall = host.widgetSnapshot(
            widgetID: CalendarPlugin.widgetID,
            size: .small1x1,
            mode: .preview,
            isCompartment: false
        )
        let liveTall = host.widgetSnapshot(
            widgetID: CalendarPlugin.widgetID,
            size: .tall1x2,
            mode: .live,
            isCompartment: false
        )
        XCTAssertEqual(previewTall?.subtitle, "tall1x2-preview-false")
        XCTAssertEqual(previewSmall?.subtitle, "small1x1-preview-false")
        XCTAssertNil(liveTall, "Preview snapshot cache must not leak into live cache key")
    }

    func testMediaRemoteBridgeSnapshotDecodingLiveElapsedAndFiltering() throws {
        // 1. Valid NetEase Cloud Music NDJSON snapshot decodes every field accurately.
        let baseEpoch: Double = 1_765_000_000.0
        let payload: [String: Any] = [
            "type": "snapshot",
            "ok": true,
            "hasInfo": true,
            "isPlaying": true,
            "bundleIdentifier": "com.netease.163music",
            "appName": "网易云音乐",
            "title": "兰亭序",
            "artist": "周杰伦",
            "album": "魔杰座",
            "duration": 253.5,
            "elapsedTime": 40.0,
            "playbackRate": 1.0,
            "timestampEpoch": baseEpoch,
            "emittedAtEpoch": baseEpoch + 0.1,
            "artworkByteCount": 128,
            "artworkHash": "fnv1a64:0123456789abcdef:128",
            "artworkBase64": "AAAA"
        ]
        let lineData = try JSONSerialization.data(withJSONObject: payload)
        let decoded = try XCTUnwrap(MediaRemoteBridgeSnapshot.decode(jsonLine: lineData))
        XCTAssertTrue(decoded.hasUsableTrackMetadata)
        XCTAssertTrue(decoded.isPlaying)
        XCTAssertEqual(decoded.bundleIdentifier, "com.netease.163music")
        XCTAssertEqual(decoded.title, "兰亭序")
        XCTAssertEqual(decoded.artist, "周杰伦")
        XCTAssertEqual(decoded.album, "魔杰座")
        XCTAssertEqual(decoded.duration ?? 0, 253.5, accuracy: 0.01)
        XCTAssertEqual(decoded.artworkHash, "fnv1a64:0123456789abcdef:128")
        XCTAssertEqual(decoded.artworkBase64, "AAAA")

        // Playing wall-clock progression advances elapsed time and clamps at duration.
        let atPlus12 = Date(timeIntervalSince1970: baseEpoch + 12.5)
        XCTAssertEqual(decoded.liveElapsedSeconds(at: atPlus12) ?? -1, 52.5, accuracy: 0.01)
        let pastEnd = Date(timeIntervalSince1970: baseEpoch + 999.0)
        XCTAssertEqual(decoded.liveElapsedSeconds(at: pastEnd) ?? -1, 253.5, accuracy: 0.01)

        // Paused track freezes elapsed time instead of advancing with wall clock.
        let paused = MediaRemoteBridgeSnapshot(
            hasInfo: true,
            isPlaying: false,
            bundleIdentifier: "com.netease.163music",
            appName: "网易云音乐",
            title: "兰亭序",
            artist: "周杰伦",
            duration: 253.5,
            elapsedTime: 40.0,
            playbackRate: 0.0,
            timestampEpoch: baseEpoch
        )
        XCTAssertEqual(paused.liveElapsedSeconds(at: atPlus12) ?? -1, 40.0, accuracy: 0.01)

        // 2. Non-snapshot lines (`ack`, `error`) and malformed payloads are ignored.
        let ackData = Data(#"{"type":"ack","ok":true,"action":"send","accepted":true}"#.utf8)
        let errData = Data(#"{"type":"error","ok":false,"error":"mediaremote_unavailable"}"#.utf8)
        XCTAssertNil(MediaRemoteBridgeSnapshot.decode(jsonLine: ackData))
        XCTAssertNil(MediaRemoteBridgeSnapshot.decode(jsonLine: errData))
        XCTAssertNil(MediaRemoteBridgeSnapshot.decode(jsonLine: Data("not-json".utf8)))
    }

    func testQingyinSystemProviderUsesIsolatedMediaRemoteBridgeAndGracefullyFallsBack() async throws {
        actor MockMediaRemoteBridge: MediaRemoteBridgeServing {
            var snapshot: MediaRemoteBridgeSnapshot?
            var isAvailable = true
            var sentCommands: [MediaTransportCommand] = []
            var soughtSeconds: [Double] = []
            var stopCount = 0
            private var handler: (@Sendable (MediaRemoteBridgeSnapshot) -> Void)?

            func setSnapshot(_ next: MediaRemoteBridgeSnapshot?) {
                snapshot = next
            }
            func setAvailable(_ next: Bool) {
                isAvailable = next
            }
            func setSnapshotHandler(_ handler: (@Sendable (MediaRemoteBridgeSnapshot) -> Void)?) async {
                self.handler = handler
            }
            func ensureActive() async -> Bool { isAvailable }
            func latestSnapshot(requestIfCold: Bool) async -> MediaRemoteBridgeSnapshot? {
                isAvailable ? snapshot : nil
            }
            func sendTransport(_ command: MediaTransportCommand) async -> Bool {
                guard isAvailable else { return false }
                sentCommands.append(command)
                return true
            }
            func seek(toSeconds seconds: Double) async -> Bool {
                guard isAvailable else { return false }
                soughtSeconds.append(seconds)
                return true
            }
            func scheduleIdleTeardown(afterSeconds: TimeInterval) async {}
            func cancelIdleTeardown() async {}
            func stop() async { stopCount += 1 }
            func emitPush(_ snap: MediaRemoteBridgeSnapshot) {
                snapshot = snap
                handler?(snap)
            }
        }

        // Generate a valid tiny PNG artwork payload in memory to verify native artwork thumbnail pipeline.
        let ctx = try XCTUnwrap(CGContext(
            data: nil, width: 16, height: 16, bitsPerComponent: 8, bytesPerRow: 16 * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        ctx.setFillColor(CGColor(red: 0.12, green: 0.62, blue: 0.50, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: 16, height: 16))
        let cgImg = try XCTUnwrap(ctx.makeImage())
        let pngOut = NSMutableData()
        let dest = try XCTUnwrap(CGImageDestinationCreateWithData(pngOut, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(dest, cgImg, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        let pngBase64 = (pngOut as Data).base64EncodedString()

        let mockBridge = MockMediaRemoteBridge()
        let nowEpoch = Date().timeIntervalSince1970
        let netEaseSnap = MediaRemoteBridgeSnapshot(
            hasInfo: true,
            isPlaying: true,
            bundleIdentifier: "com.netease.163music",
            appName: "网易云音乐",
            title: "青花瓷",
            artist: "周杰伦",
            album: "我很忙",
            duration: 239.0,
            elapsedTime: 60.0,
            playbackRate: 1.0,
            timestampEpoch: nowEpoch,
            emittedAtEpoch: nowEpoch,
            artworkByteCount: pngOut.length,
            artworkHash: "fnv1a64:test-qinghuaci:\(pngOut.length)",
            artworkBase64: pngBase64
        )
        await mockBridge.setSnapshot(netEaseSnap)

        let provider = SystemMediaControlProvider(
            mediaRemoteBridge: mockBridge,
            runningBundleChecker: { $0 == "com.netease.163music" },
            activeCoreSourcesProvider: { [] }
        )

        // 1. Live snapshot resolves full metadata, native artwork thumbnail, exact duration & seek support.
        let snap = await provider.currentSnapshot(preferredPlayer: nil)
        XCTAssertEqual(snap.state, .playing)
        XCTAssertEqual(snap.trackTitle, "青花瓷")
        XCTAssertEqual(snap.artist, "周杰伦")
        XCTAssertEqual(snap.album, "我很忙")
        XCTAssertEqual(snap.sourceBundleID, "com.netease.163music")
        XCTAssertEqual(snap.duration ?? 0, 239.0, accuracy: 0.1)
        XCTAssertGreaterThanOrEqual(snap.position ?? 0, 59.5)
        XCTAssertTrue(snap.supportsSeek)
        XCTAssertTrue(snap.supportsTransport)
        XCTAssertNotNil(snap.artworkBase64, "Native MediaRemote artwork must be thumbnailed and surfaced")
        XCTAssertNotNil(snap.artworkDominantHex, "Artwork accent hex should be extracted from native cover")

        // 2. Transport & seek commands route directly to the isolated MediaRemote bridge.
        _ = await provider.perform(.nextTrack, preferredPlayer: nil)
        _ = await provider.seek(toFraction: 0.5, preferredPlayer: nil)
        let commands = await mockBridge.sentCommands
        let seeks = await mockBridge.soughtSeconds
        XCTAssertEqual(commands, [.nextTrack])
        XCTAssertEqual(seeks.count, 1)
        XCTAssertEqual(seeks[0], 119.5, accuracy: 0.5)

        // 3. Graceful fallback when bridge becomes unavailable (e.g., future macOS restriction).
        await mockBridge.setAvailable(false)
        await mockBridge.setSnapshot(nil)
        await provider.stopObserving()
        let stops = await mockBridge.stopCount
        XCTAssertEqual(stops, 1)
    }

    func testQingyinSystemProviderClearsStalePlaybackWhenPlayerTerminates() async throws {
        actor StaleBridgeMock: MediaRemoteBridgeServing {
            var snapshot: MediaRemoteBridgeSnapshot?
            var invalidatedBundles: [String] = []
            func setSnapshot(_ next: MediaRemoteBridgeSnapshot?) { snapshot = next }
            func setSnapshotHandler(_ handler: (@Sendable (MediaRemoteBridgeSnapshot) -> Void)?) async {}
            func ensureActive() async -> Bool { true }
            func latestSnapshot(requestIfCold: Bool) async -> MediaRemoteBridgeSnapshot? { snapshot }
            func sendTransport(_ command: MediaTransportCommand) async -> Bool { true }
            func seek(toSeconds seconds: Double) async -> Bool { true }
            func scheduleIdleTeardown(afterSeconds: TimeInterval) async {}
            func cancelIdleTeardown() async {}
            func stop() async { snapshot = nil }
            func invalidateCachedSnapshot(forBundleIdentifier bundleIdentifier: String) async {
                invalidatedBundles.append(bundleIdentifier)
                if snapshot?.bundleIdentifier == bundleIdentifier {
                    snapshot = nil
                }
            }
        }

        final class RunningBox: @unchecked Sendable {
            private let lock = NSLock()
            private var running = true
            var isRunning: Bool {
                get { lock.withLock { running } }
                set { lock.withLock { running = newValue } }
            }
        }

        let runningBox = RunningBox()
        let mockBridge = StaleBridgeMock()
        let nowEpoch = Date().timeIntervalSince1970
        let playingSnap = MediaRemoteBridgeSnapshot(
            hasInfo: true,
            isPlaying: true,
            bundleIdentifier: "com.netease.163music",
            appName: "网易云音乐",
            title: "兰亭序",
            artist: "周杰伦",
            album: "魔杰座",
            duration: 253.0,
            elapsedTime: 42.0,
            playbackRate: 1.0,
            timestampEpoch: nowEpoch,
            emittedAtEpoch: nowEpoch,
            artworkByteCount: 0,
            artworkHash: "",
            artworkBase64: nil
        )
        await mockBridge.setSnapshot(playingSnap)

        let provider = SystemMediaControlProvider(
            mediaRemoteBridge: mockBridge,
            runningBundleChecker: { bundleID in
                bundleID == "com.netease.163music" && runningBox.isRunning
            },
            activeCoreSourcesProvider: { [] }
        )

        let live = await provider.currentSnapshot(preferredPlayer: nil)
        XCTAssertEqual(live.state, .playing)
        XCTAssertEqual(live.sourceBundleID, "com.netease.163music")

        // Simulate the music player quitting while MediaRemote still holds a stale `isPlaying: true` cache.
        runningBox.isRunning = false
        await provider.handleApplicationTerminated(bundleIdentifier: "com.netease.163music")
        let invalidated = await mockBridge.invalidatedBundles
        XCTAssertTrue(invalidated.contains("com.netease.163music"))

        let afterQuit = await provider.currentSnapshot(preferredPlayer: nil)
        XCTAssertFalse(afterQuit.isPlaying, "Stale MediaRemote playback must clear immediately after the player exits")
    }

    @MainActor
    func testFlowDeckAllSizesFitInsetBoundsAndCompartmentRendering() async throws {
        let blobStore = try ManagedBlobStore(mode: .memoryOnly)
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobStore)
        let tasks = TaskEngine()
        let orchestrator = WorkflowOrchestrator(
            repository: repo,
            store: WorkflowPersistenceStore(mode: .ephemeral),
            taskEngine: tasks
        )
        let flowPlugin = FlowPlugin(
            runner: FlowPresetRunner(repository: repo, taskEngine: tasks),
            orchestrator: orchestrator
        )

        // Clear seeded starter workflows so we exercise true empty-store preview and live empty state.
        orchestrator.workflows = []

        // 1. Empty orchestrator in .preview mode produces localized preview FlowDeck items.
        let emptyPreview = await flowPlugin.renderIslandWidget(
            widgetID: "builtin.flow.quickRuns",
            size: .wide2x1,
            mode: .preview,
            isCompartment: false,
            fieldValues: [:]
        )
        guard case .flowDeck(_, let previewModel) = emptyPreview.nodes.first else {
            return XCTFail("Expected .flowDeck node for FlowPlugin preview")
        }
        XCTAssertEqual(previewModel.layout, .wide2x1)
        XCTAssertEqual(previewModel.status, .active)
        XCTAssertEqual(previewModel.items.count, 4)
        XCTAssertEqual(previewModel.items.first?.name, "island.widget.flowQuickRuns.preview.ocr")
        XCTAssertEqual(previewModel.items.first?.stepIconNames, ["ocr", "textClean", "export"])

        // 2. Empty orchestrator in .live mode emits .empty status.
        let emptyLive = await flowPlugin.renderIslandWidget(
            widgetID: "builtin.flow.quickRuns",
            size: .small1x1,
            mode: .live,
            isCompartment: false,
            fieldValues: [:]
        )
        guard case .flowDeck(_, let emptyLiveModel) = emptyLive.nodes.first else {
            return XCTFail("Expected .flowDeck node for empty live FlowPlugin")
        }
        XCTAssertEqual(emptyLiveModel.status, .empty)
        XCTAssertTrue(emptyLiveModel.items.isEmpty)

        // 3. Populate dense multi-step workflows (including pinned priority) and verify pipeline extraction.
        let wfPinned = SerialWorkflowDefinition(
            name: "截屏识字并清洗复制到剪贴板",
            steps: [
                WorkflowStep(kind: .ocrExtract(languages: [.zhHans, .enUS], cleanLineWraps: true)),
                WorkflowStep(kind: .cleanText(mergeLineWraps: true, trimWhitespace: true, collapseBlankLines: true)),
                WorkflowStep(kind: .onDeviceAI(task: .summarize, instruction: "", outputFormat: .json)),
                WorkflowStep(kind: .deliverOutput(copyTextToPasteboard: true, saveToDesk: true, exportDirectoryPath: nil))
            ],
            isPinned: true,
            iconName: "ocr"
        )
        let wfImage = SerialWorkflowDefinition(
            name: "HEIC Compact & Archive Bundle",
            steps: [
                WorkflowStep(kind: .convertImage(format: .heic, compressionQuality: 0.8, maxPixelDimension: 1920, stripMetadata: true)),
                WorkflowStep(kind: .bundleZip(archiveBaseName: "Export")),
                WorkflowStep(kind: .deliverOutput(copyTextToPasteboard: false, saveToDesk: true, exportDirectoryPath: nil))
            ],
            iconName: "convert"
        )
        let wfRename = SerialWorkflowDefinition(
            name: "批量规范命名归档",
            steps: [
                WorkflowStep(kind: .renamePattern(template: "weave_{index}")),
                WorkflowStep(kind: .bundleZip(archiveBaseName: "Batch"))
            ],
            iconName: "archive"
        )
        let wfClean = SerialWorkflowDefinition(
            name: "Markdown Clean & Export",
            steps: [
                WorkflowStep(kind: .cleanText(mergeLineWraps: true, trimWhitespace: true, collapseBlankLines: true)),
                WorkflowStep(kind: .deliverOutput(copyTextToPasteboard: true, saveToDesk: false, exportDirectoryPath: nil))
            ],
            iconName: "textClean"
        )
        orchestrator.saveWorkflow(wfImage)
        orchestrator.saveWorkflow(wfRename)
        orchestrator.saveWorkflow(wfClean)
        orchestrator.saveWorkflow(wfPinned)

        let compSnap = await flowPlugin.renderIslandWidget(
            widgetID: "builtin.flow.quickRuns",
            size: .wide2x1,
            mode: .live,
            isCompartment: true,
            fieldValues: [:]
        )
        guard case .flowDeck(_, let compModel) = compSnap.nodes.first else {
            return XCTFail("Expected .flowDeck node for FlowPlugin compartment")
        }
        XCTAssertEqual(compModel.layout, .compartment)
        XCTAssertEqual(compModel.items.first?.name, wfPinned.name, "Pinned workflows should surface first")
        XCTAssertEqual(compModel.items.first?.stepCount, 4)
        XCTAssertEqual(compModel.items.first?.stepIconNames, ["ocr", "textClean", "aiSpark", "export"])

        // 4. Verify zero-overflow intrinsic bounds across all 4 Bento footprints (standard & Smart Stack narrow) + empty state.
        for size in IslandWidgetSize.allCases {
            let liveSnap = await flowPlugin.renderIslandWidget(
                widgetID: "builtin.flow.quickRuns",
                size: size,
                mode: .live,
                isCompartment: false,
                fieldValues: [:]
            )
            guard case .flowDeck(_, let liveModel) = liveSnap.nodes.first else {
                return XCTFail("Expected .flowDeck for \(size.rawValue)")
            }
            let emptyModel = JadeFlowDeckModel(
                layout: liveModel.layout,
                status: .empty,
                title: liveModel.title,
                items: [],
                totalCount: 0,
                openStudioActionID: "openStudio",
                isPreviewMode: false
            )

            let frameSize = CGSize(
                width: CGFloat(size.columnSpan) * CGFloat(IslandBentoGridSolver.unitCellWidth)
                    + CGFloat(max(0, size.columnSpan - 1)) * CGFloat(IslandBentoGridSolver.columnSpacing),
                height: CGFloat(size.rowSpan) * CGFloat(IslandBentoGridSolver.unitCellHeight)
                    + CGFloat(max(0, size.rowSpan - 1)) * CGFloat(IslandBentoGridSolver.rowSpacing)
            )
            let widthVariants: [(label: String, innerWidth: CGFloat)] = [
                ("bento", frameSize.width - 24),
                ("smartStack", frameSize.width - 24 - 7)
            ]
            let innerHeight = frameSize.height - 20

            for (variantLabel, innerWidth) in widthVariants {
                for (stateLabel, modelToCheck) in [("populated", liveModel), ("empty", emptyModel)] {
                    let view = JadeObsidianFlowDeckView(
                        pluginID: FlowPlugin.pluginID,
                        surfaceID: "builtin.flow.quickRuns",
                        model: modelToCheck,
                        resolveText: { key in
                            switch key {
                            case "island.widget.flowQuickRuns.title": "快捷织流"
                            case "island.widget.flowQuickRuns.studioShort": "编排工坊"
                            case "island.widget.flowQuickRuns.empty": "暂无可执行织流"
                            case "island.widget.flowQuickRuns.stepsFormat": "%lld 步"
                            case "island.widget.flowQuickRuns.running": "运行中"
                            case "plugin.flow.cmd.openStudio": "打开织流编排工坊"
                            default: key
                            }
                        },
                        onAction: { _ in }
                    )
                    .frame(width: innerWidth, alignment: .topLeading)
                    .environment(\.jadeSurfacePalette, .obsidianGold)

                    let hosting = NSHostingView(rootView: view)
                    hosting.sizingOptions = [.intrinsicContentSize]
                    hosting.frame = CGRect(origin: .zero, size: CGSize(width: innerWidth, height: innerHeight))
                    hosting.layoutSubtreeIfNeeded()

                    XCTAssertLessThanOrEqual(
                        hosting.fittingSize.width,
                        innerWidth + 0.5,
                        "FlowDeck \(size.rawValue) [\(variantLabel)/\(stateLabel)] min width \(hosting.fittingSize.width) must not exceed \(innerWidth)"
                    )
                    XCTAssertLessThanOrEqual(
                        hosting.fittingSize.height,
                        innerHeight + 0.5,
                        "FlowDeck \(size.rawValue) [\(variantLabel)/\(stateLabel)] min height \(hosting.fittingSize.height) must not exceed \(innerHeight)"
                    )
                }
            }
        }

        // 5. Compartment renders cleanly at standard width without horizontal overflow.
        let compView = JadeObsidianFlowDeckView(
            pluginID: FlowPlugin.pluginID,
            surfaceID: "builtin.flow.quickRuns",
            model: compModel,
            resolveText: { $0 == "island.widget.flowQuickRuns.stepsFormat" ? "%lld 步" : $0 },
            onAction: { _ in }
        )
        .frame(width: 416, alignment: .topLeading)
        .environment(\.jadeSurfacePalette, .obsidianGold)
        let compHosting = NSHostingView(rootView: compView)
        compHosting.sizingOptions = [.intrinsicContentSize]
        compHosting.frame = CGRect(origin: .zero, size: CGSize(width: 416, height: 240))
        compHosting.layoutSubtreeIfNeeded()
        XCTAssertLessThanOrEqual(compHosting.fittingSize.width, 416.5)
        XCTAssertGreaterThan(compHosting.fittingSize.height, 80)
    }
}
