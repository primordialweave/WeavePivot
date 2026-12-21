import AppKit
import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import XCTest
@testable import WeaveCalendarPlugin
@testable import WeaveDesignSystem
@testable import WeaveKernelCore
@testable import WeavePluginKit

final class YuelingCalendarInstrumentTests: XCTestCase {

    private final class MockCalendarProvider: CalendarEventProviding, @unchecked Sendable {
        let state: CalendarAuthorizationState
        let events: [CalendarAgendaItem]

        init(state: CalendarAuthorizationState = .authorized, events: [CalendarAgendaItem]) {
            self.state = state
            self.events = events
        }

        func authorizationState() async -> CalendarAuthorizationState { state }
        func requestAccess() async -> CalendarAuthorizationState { state }
        func fetchEvents(from startDate: Date, to endDate: Date, includeAllDay: Bool) async -> [CalendarAgendaItem] {
            includeAllDay ? events : events.filter { !$0.isAllDay }
        }
    }

    @MainActor
    func testYuelingSupportsFourSizesImminentEclipseLockControlCenterMistAndDynamicDrawer() async throws {
        let now = Date()
        let startSoon = now.addingTimeInterval(252) // 04:12 away -> qualifies for auto State 02 Eclipse Lock
        let endSoon = startSoon.addingTimeInterval(2700)
        let later = now.addingTimeInterval(7200)
        let laterEnd = later.addingTimeInterval(3600)

        let mockEvents = [
            CalendarAgendaItem(
                id: "ev-imminent",
                title: "Design Critique",
                startDate: startSoon,
                endDate: endSoon,
                isAllDay: false,
                calendarTitle: "Studio",
                location: "Studio A",
                meetingURLString: "https://meet.example.com/critique",
                calendarColorHex: "#D6B778"
            ),
            CalendarAgendaItem(
                id: "ev-later",
                title: "Shader Architecture",
                startDate: later,
                endDate: laterEnd,
                isAllDay: false,
                calendarTitle: "Studio",
                location: "Studio B",
                meetingURLString: nil,
                calendarColorHex: "#7CD4B0"
            )
        ]

        let plugin = CalendarPlugin(
            provider: MockCalendarProvider(events: mockEvents),
            nowProvider: { now }
        )
        let widget = try XCTUnwrap(plugin.islandWidgets.first)
        XCTAssertEqual(
            widget.supportedSizes,
            [.small1x1, .wide2x1, .tall1x2, .canvas2x2],
            "Yueling must support all four Island Bento footprints including 1×2 Vertical Almanac Meridian"
        )

        let ctx = PluginContext(
            pluginID: CalendarPlugin.pluginID,
            grantedCapabilities: [.calendarRead, .pasteboardWrite],
            kernelVersion: SemanticVersion(major: 1, minor: 0, patch: 0)
        )
        try await plugin.activate(context: ctx)
        defer { Task { await plugin.deactivate() } }

        // 1. Verify 1×2 & compartment snapshots populate startEpoch, endEpoch, dayFraction & snapshotEpoch
        let tallSnap = await plugin.renderIslandWidget(
            widgetID: CalendarPlugin.widgetID,
            size: .tall1x2,
            isCompartment: false,
            fieldValues: [:]
        )
        guard case .calendarDeck(_, let tallModel) = tallSnap.nodes.first else {
            return XCTFail("Expected .calendarDeck for 1×2 Vertical Almanac Meridian")
        }
        XCTAssertEqual(tallModel.layout, .tall1x2)
        XCTAssertNotNil(tallModel.snapshotEpoch)
        XCTAssertEqual(tallModel.events.count, 2)
        XCTAssertNotNil(tallModel.events.first?.startEpoch)
        XCTAssertNotNil(tallModel.events.first?.dayFraction)

        // 2. Verify State 02 automatic Imminent Meeting Lock detection (≤ 5 min) & MM:SS formatting
        let snapshotEpoch = try XCTUnwrap(tallModel.snapshotEpoch)
        let imminent = JadeObsidianCalendarDeckView.imminentMeetingEvent(in: tallModel, nowEpoch: snapshotEpoch)
        XCTAssertEqual(imminent?.id, "ev-imminent")
        XCTAssertEqual(JadeObsidianCalendarDeckView.formattedCountdownMMSS(secondsRemaining: 252), "04:12")

        let farFutureEvent = JadeCalendarDeckEvent(
            id: "ev-far",
            title: "Far Future Sync",
            timeLabel: "19:00",
            meetingURL: "https://meet.example.com/far",
            startEpoch: snapshotEpoch + 3600,
            endEpoch: snapshotEpoch + 7200
        )
        let calmModel = JadeCalendarDeckModel(
            layout: .compartment,
            status: .authorized,
            events: [farFutureEvent],
            spotlightEvent: farFutureEvent,
            isViewingToday: true,
            snapshotEpoch: snapshotEpoch
        )
        XCTAssertNil(
            JadeObsidianCalendarDeckView.imminentMeetingEvent(in: calmModel, nowEpoch: snapshotEpoch),
            "Meetings > 5 minutes away must remain in State 01 Meridian Overview"
        )

        // 3. Control Center 2×2, 4×2 & Mist Eclipse Iris Shutter redaction (zero private leakage)
        let cc2x2 = await plugin.controlCenterState(for: ControlCenterBuiltInID.calendarAgenda, size: .card2x2, mistEnabled: false)
        XCTAssertFalse(cc2x2.isMistRedacted)
        if case .calendarDeck(_, let cc2x2Model) = cc2x2.cardSnapshot?.nodes.first {
            XCTAssertEqual(cc2x2Model.controlCenterTileSize, .card2x2)
        } else {
            XCTFail("Expected .calendarDeck for Control Center 2×2")
        }

        let cc4x2 = await plugin.controlCenterState(for: ControlCenterBuiltInID.calendarAgenda, size: .wide4x2, mistEnabled: false)
        if case .calendarDeck(_, let cc4x2Model) = cc4x2.cardSnapshot?.nodes.first {
            XCTAssertEqual(cc4x2Model.controlCenterTileSize, .wide4x2)
        } else {
            XCTFail("Expected .calendarDeck for Control Center 4×2")
        }

        let ccMist = await plugin.controlCenterState(for: ControlCenterBuiltInID.calendarAgenda, size: .card2x2, mistEnabled: true)
        XCTAssertTrue(ccMist.isMistRedacted)
        if case .calendarDeck(_, let mistModel) = ccMist.cardSnapshot?.nodes.first {
            XCTAssertEqual(mistModel.status, .mistRedacted)
            XCTAssertTrue(mistModel.events.isEmpty)
            XCTAssertNil(mistModel.spotlightEvent)
            XCTAssertFalse(mistModel.todayDayNumber.isEmpty)
        } else {
            XCTFail("Expected mistRedacted .calendarDeck for Mist Eclipse Iris Shutter")
        }

        // 4. Compartment State 01, State 02 Eclipse Lock, and Expanded Month Almanac Drawer heights
        let sampleCells = Self.makeDecember2026DayCells()
        let compModel = JadeCalendarDeckModel(
            layout: .compartment,
            status: .authorized,
            title: "calendar.widget.title",
            monthTitle: "DEC / 12月",
            todayDayNumber: "20",
            todayMonthShort: "DEC",
            todayLunarShort: "冬月十一",
            weekdaySymbols: ["S", "M", "T", "W", "T", "F", "S"],
            dayCells: sampleCells,
            events: [farFutureEvent],
            spotlightEvent: farFutureEvent,
            isViewingToday: true,
            snapshotEpoch: snapshotEpoch
        )
        let s1Host = NSHostingController(
            rootView: JadeObsidianCalendarDeckView(
                pluginID: CalendarPlugin.pluginID,
                surfaceID: CalendarPlugin.widgetID,
                model: compModel,
                initialEclipseLock: false,
                initialExpandedMonth: false,
                resolveText: Self.resolveSampleText,
                onAction: { _ in }
            )
            .environment(\.jadeSurfacePalette, .obsidianGold)
        )
        let s2Host = NSHostingController(
            rootView: JadeObsidianCalendarDeckView(
                pluginID: CalendarPlugin.pluginID,
                surfaceID: CalendarPlugin.widgetID,
                model: compModel,
                initialEclipseLock: true,
                initialExpandedMonth: false,
                resolveText: Self.resolveSampleText,
                onAction: { _ in }
            )
            .environment(\.jadeSurfacePalette, .obsidianGold)
        )
        let drawerHost = NSHostingController(
            rootView: JadeObsidianCalendarDeckView(
                pluginID: CalendarPlugin.pluginID,
                surfaceID: CalendarPlugin.widgetID,
                model: compModel,
                initialEclipseLock: false,
                initialExpandedMonth: true,
                resolveText: Self.resolveSampleText,
                onAction: { _ in }
            )
            .environment(\.jadeSurfacePalette, .obsidianGold)
        )
        let s1Size = s1Host.sizeThatFits(in: CGSize(width: 584, height: 500))
        let s2Size = s2Host.sizeThatFits(in: CGSize(width: 584, height: 500))
        let drawerSize = drawerHost.sizeThatFits(in: CGSize(width: 584, height: 500))
        XCTAssertGreaterThanOrEqual(s1Size.height, 180)
        XCTAssertGreaterThan(s2Size.height, s1Size.height)
        XCTAssertGreaterThan(drawerSize.height, s1Size.height + 90)
    }

    @MainActor
    func testYuelingHorologicalInstrumentsVisualProofSheets() throws {
        let proofDir = ProcessInfo.processInfo.environment["WEAVE_YUELING_PROOF_DIR"]
            ?? ProcessInfo.processInfo.environment["TEST_RUNNER_WEAVE_YUELING_PROOF_DIR"]

        // Fixed deterministic timestamp: 2026-12-20 14:00 local-ish (snapshotEpoch used for solarProgress & countdown)
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone.current
        let refDate = cal.date(from: DateComponents(year: 2026, month: 12, day: 20, hour: 14, minute: 0)) ?? Date()
        let refEpoch = refDate.timeIntervalSince1970
        let cells = Self.makeDecember2026DayCells()
        let weekdays = ["S", "M", "T", "W", "T", "F", "S"]

        let evMorning = JadeCalendarDeckEvent(
            id: "b1", title: "Morning Assembly // 晨會", timeLabel: "09:30",
            meetingURL: "https://meet.example.com/m", startEpoch: refEpoch - 16_200, dayFraction: 9.5 / 24.0
        )
        let evTransit = JadeCalendarDeckEvent(
            id: "b2", title: "Solar Transit Review // 日行", timeLabel: "11:00",
            meetingURL: nil, startEpoch: refEpoch - 10_800, dayFraction: 11.0 / 24.0
        )
        let evCritique = JadeCalendarDeckEvent(
            id: "b3", title: "Design Critique // 審稿", timeLabel: "14:00",
            countdownLabel: "04:12", meetingURL: "https://meet.example.com/critique",
            isOngoing: true, startEpoch: refEpoch + 252, dayFraction: 14.0 / 24.0
        )
        let evAstral = JadeCalendarDeckEvent(
            id: "b4", title: "Astral System Sync // 宿軌", timeLabel: "16:30",
            meetingURL: "https://meet.example.com/astral", startEpoch: refEpoch + 9000, dayFraction: 16.5 / 24.0
        )
        let evHorizon = JadeCalendarDeckEvent(
            id: "b5", title: "Horizon Review // 昏暮", timeLabel: "19:00",
            meetingURL: nil, startEpoch: refEpoch + 18_000, dayFraction: 19.0 / 24.0
        )

        let compEvents = [
            JadeCalendarDeckEvent(
                id: "c1", title: "Design Critique", timeLabel: "10:30",
                countdownLabel: "04:12", meetingURL: "https://meet.example.com/critique",
                startEpoch: refEpoch + 252, dayFraction: 10.5 / 24.0
            ),
            JadeCalendarDeckEvent(
                id: "c2", title: "Shader Architecture", timeLabel: "14:00",
                meetingURL: "https://meet.example.com/shader", startEpoch: refEpoch + 7200, dayFraction: 14.0 / 24.0
            ),
            JadeCalendarDeckEvent(
                id: "c3", title: "Studio Sync", timeLabel: "16:30",
                meetingURL: "https://meet.example.com/sync", startEpoch: refEpoch + 14_400, dayFraction: 16.5 / 24.0
            )
        ]

        let ccEvents = [
            JadeCalendarDeckEvent(
                id: "cc1", title: "Design Review", timeLabel: "10:30",
                meetingURL: "https://meet.example.com/review", startEpoch: refEpoch - 12_600, dayFraction: 10.5 / 24.0
            ),
            JadeCalendarDeckEvent(
                id: "cc2", title: "Studio Sync", timeLabel: "14:00",
                meetingURL: "https://meet.example.com/sync", startEpoch: refEpoch + 600, dayFraction: 14.0 / 24.0
            )
        ]

        // 1. Island 4-Size Obsidian Black-Gold Bento Matrix (exact live Island dimensions: 136 / 284 pt)
        let bentoSheet = VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .top, spacing: 20) {
                JadeObsidianCalendarDeckView(
                    pluginID: CalendarPlugin.pluginID,
                    surfaceID: "proof.1x1",
                    model: JadeCalendarDeckModel(
                        layout: .compact1x1, status: .authorized, title: "YUELING",
                        monthTitle: "DEC / 12月", todayDayNumber: "20", todayMonthShort: "DEC",
                        todayLunarShort: "冬月十一", events: [evCritique, evAstral], spotlightEvent: evCritique,
                        isPreviewMode: true, snapshotEpoch: refEpoch
                    ),
                    resolveText: Self.resolveSampleText,
                    onAction: { _ in }
                )
                .frame(width: 136, height: 136)

                JadeObsidianCalendarDeckView(
                    pluginID: CalendarPlugin.pluginID,
                    surfaceID: "proof.2x1",
                    model: JadeCalendarDeckModel(
                        layout: .wide2x1, status: .authorized, title: "YUELING",
                        monthTitle: "DEC / 12月", todayDayNumber: "20", todayMonthShort: "DEC",
                        todayLunarShort: "冬月十一", events: [evMorning, evTransit, evCritique, evAstral, evHorizon],
                        spotlightEvent: evCritique, isPreviewMode: true, snapshotEpoch: refEpoch
                    ),
                    resolveText: Self.resolveSampleText,
                    onAction: { _ in }
                )
                .frame(width: 284, height: 136)
            }

            HStack(alignment: .top, spacing: 20) {
                JadeObsidianCalendarDeckView(
                    pluginID: CalendarPlugin.pluginID,
                    surfaceID: "proof.1x2",
                    model: JadeCalendarDeckModel(
                        layout: .tall1x2, status: .authorized, title: "YUELING",
                        monthTitle: "DEC / 12月", todayDayNumber: "20", todayMonthShort: "DEC",
                        todayLunarShort: "冬月十一", events: [evMorning, evTransit, evCritique, evAstral],
                        spotlightEvent: evCritique, isPreviewMode: true, snapshotEpoch: refEpoch
                    ),
                    resolveText: Self.resolveSampleText,
                    onAction: { _ in }
                )
                .frame(width: 136, height: 284)

                JadeObsidianCalendarDeckView(
                    pluginID: CalendarPlugin.pluginID,
                    surfaceID: "proof.2x2",
                    model: JadeCalendarDeckModel(
                        layout: .canvas2x2, status: .authorized, title: "YUELING",
                        monthTitle: "DEC / 12月", todayDayNumber: "20", todayMonthShort: "DEC",
                        todayLunarShort: "冬月十一", weekdaySymbols: weekdays, dayCells: cells,
                        events: [evCritique, evAstral, evHorizon], spotlightEvent: evCritique,
                        isPreviewMode: true, snapshotEpoch: refEpoch
                    ),
                    resolveText: Self.resolveSampleText,
                    onAction: { _ in }
                )
                .frame(width: 284, height: 284)
            }
        }
        .padding(28)
        .background(Color(red: 0.045, green: 0.048, blue: 0.054))
        .environment(\.jadeSurfacePalette, .obsidianGold)
        .environment(\.islandSurfaceStyle, .pureObsidian)
        .environment(\.colorScheme, .dark)

        // 2. Independent Compartment State 01 (Meridian Overview) + State 02 (Imminent Meeting Eclipse Lock)
        let compModelOverview = JadeCalendarDeckModel(
            layout: .compartment, status: .authorized, title: "YUELING",
            monthTitle: "DEC / 12月", todayDayNumber: "20", todayMonthShort: "DEC",
            todayLunarShort: "冬月十一", weekdaySymbols: weekdays, dayCells: cells,
            events: [
                JadeCalendarDeckEvent(id: "o1", title: "Design Critique", timeLabel: "10:30", meetingURL: "https://meet.example.com/1", startEpoch: refEpoch + 3600, dayFraction: 10.5 / 24.0),
                JadeCalendarDeckEvent(id: "o2", title: "Shader Architecture", timeLabel: "14:00", meetingURL: "https://meet.example.com/2", startEpoch: refEpoch + 7200, dayFraction: 14.0 / 24.0),
                JadeCalendarDeckEvent(id: "o3", title: "Studio Sync", timeLabel: "16:30", meetingURL: "https://meet.example.com/3", startEpoch: refEpoch + 10_800, dayFraction: 16.5 / 24.0)
            ],
            spotlightEvent: nil, isViewingToday: true, isPreviewMode: true, snapshotEpoch: refEpoch
        )
        let compModelEclipse = JadeCalendarDeckModel(
            layout: .compartment, status: .authorized, title: "YUELING",
            monthTitle: "DEC / 12月", todayDayNumber: "20", todayMonthShort: "DEC",
            todayLunarShort: "冬月十一", weekdaySymbols: weekdays, dayCells: cells,
            events: compEvents, spotlightEvent: compEvents.first,
            isViewingToday: true, isPreviewMode: true, snapshotEpoch: refEpoch
        )
        let compartmentSheet = VStack(spacing: 26) {
            JadeObsidianCalendarDeckView(
                pluginID: CalendarPlugin.pluginID,
                surfaceID: "proof.comp.overview",
                model: compModelOverview,
                initialEclipseLock: false,
                resolveText: Self.resolveSampleText,
                onAction: { _ in }
            )
            .frame(width: 584)

            JadeObsidianCalendarDeckView(
                pluginID: CalendarPlugin.pluginID,
                surfaceID: "proof.comp.eclipse",
                model: compModelEclipse,
                initialEclipseLock: true,
                resolveText: Self.resolveSampleText,
                onAction: { _ in }
            )
            .frame(width: 584)
        }
        .padding(28)
        .background(Color(red: 0.045, green: 0.048, blue: 0.054))
        .environment(\.jadeSurfacePalette, .obsidianGold)
        .environment(\.islandSurfaceStyle, .pureObsidian)
        .environment(\.colorScheme, .dark)

        // 3. Control Center Song Celadon (Light & Dark) — 4×2 Meridian Bar, 2×2 Moonphase Card, 2×2 Mist Eclipse Iris Shutter
        let ccSheet = VStack(spacing: 24) {
            ccProofRow(events: ccEvents, refEpoch: refEpoch, scheme: .light)
            ccProofRow(events: ccEvents, refEpoch: refEpoch, scheme: .dark)
        }
        .padding(24)
        .background(Color(red: 0.85, green: 0.90, blue: 0.89))

        let bentoImg = renderRetinaImage(bentoSheet, size: CGSize(width: 496, height: 496))
        let compImg = renderRetinaImage(compartmentSheet, size: CGSize(width: 640, height: 484))
        let ccImg = renderRetinaImage(ccSheet, size: CGSize(width: 720, height: 392))

        XCTAssertGreaterThan(bentoImg.width, 400)
        XCTAssertGreaterThan(compImg.width, 500)
        XCTAssertGreaterThan(ccImg.width, 600)

        if let proofDir, !proofDir.isEmpty {
            let dirURL = URL(fileURLWithPath: proofDir, isDirectory: true)
            try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
            try writePNG(bentoImg, to: dirURL.appendingPathComponent("yueling-bento-matrix.png"))
            try writePNG(compImg, to: dirURL.appendingPathComponent("yueling-compartment-states.png"))
            try writePNG(ccImg, to: dirURL.appendingPathComponent("yueling-control-center.png"))
        }
    }

    @MainActor
    private func ccProofRow(events: [JadeCalendarDeckEvent], refEpoch: Double, scheme: ColorScheme) -> some View {
        let model4x2 = JadeCalendarDeckModel(
            layout: .wide2x1, status: .authorized, title: "YUELING",
            monthTitle: "DEC", todayDayNumber: "20", todayMonthShort: "DEC",
            todayLunarShort: "冬月十一", events: events, spotlightEvent: events.last,
            isPreviewMode: true, controlCenterTileSize: .wide4x2, snapshotEpoch: refEpoch
        )
        let model2x2 = JadeCalendarDeckModel(
            layout: .compact1x1, status: .authorized, title: "YUELING",
            monthTitle: "DEC", todayDayNumber: "20", todayMonthShort: "DEC",
            todayLunarShort: "冬月十一", events: events, spotlightEvent: events.last,
            isPreviewMode: true, controlCenterTileSize: .card2x2, snapshotEpoch: refEpoch
        )
        let modelMist = JadeCalendarDeckModel(
            layout: .compact1x1, status: .mistRedacted, title: "YUELING",
            todayDayNumber: "20", todayMonthShort: "DEC",
            isPreviewMode: true, controlCenterTileSize: .card2x2, snapshotEpoch: refEpoch
        )
        return HStack(spacing: 16) {
            JadeObsidianCalendarDeckView(
                pluginID: CalendarPlugin.pluginID,
                surfaceID: "proof.cc.4x2",
                model: model4x2,
                compactControlCenterCard: true,
                resolveText: Self.resolveSampleText,
                onAction: { _ in }
            )
            .frame(width: 316, height: 144)

            JadeObsidianCalendarDeckView(
                pluginID: CalendarPlugin.pluginID,
                surfaceID: "proof.cc.2x2",
                model: model2x2,
                compactControlCenterCard: true,
                resolveText: Self.resolveSampleText,
                onAction: { _ in }
            )
            .frame(width: 162, height: 144)

            JadeObsidianCalendarDeckView(
                pluginID: CalendarPlugin.pluginID,
                surfaceID: "proof.cc.mist",
                model: modelMist,
                compactControlCenterCard: true,
                resolveText: Self.resolveSampleText,
                onAction: { _ in }
            )
            .frame(width: 152, height: 144)
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(scheme == .dark ? Color(red: 0.06, green: 0.09, blue: 0.085) : Color(red: 0.89, green: 0.93, blue: 0.92))
        )
        .environment(\.jadeSurfacePalette, .celadon)
        .environment(\.colorScheme, scheme)
    }

    private static func makeDecember2026DayCells() -> [JadeCalendarDeckDayCell] {
        // Dec 1..31 with 4 trailing placeholders to fill 35 cells (5 rows)
        let hotDays: Set<Int> = [20, 26, 30]
        return (1...35).map { idx in
            let isCurrent = idx <= 31
            let dayNum = isCurrent ? idx : (idx - 31)
            return JadeCalendarDeckDayCell(
                id: isCurrent ? "2026-12-\(String(format: "%02d", dayNum))" : "2027-01-0\(dayNum)",
                dayNumber: dayNum,
                lunarShort: nil,
                isCurrentMonth: isCurrent,
                isToday: isCurrent && dayNum == 20,
                isSelected: isCurrent && dayNum == 20,
                isWeekend: (idx % 7 == 1) || (idx % 7 == 0),
                dotHexes: (isCurrent && hotDays.contains(dayNum)) ? ["#E2C17A"] : []
            )
        }
    }

    private static func resolveSampleText(_ key: String) -> String {
        switch key {
        case "calendar.widget.title": return "YUELING"
        case "calendar.action.slideToJoin": return "SLIDE TO JOIN"
        case "calendar.action.joinShort": return "Join"
        case "calendar.action.joinMeeting": return "Join Meeting"
        case "calendar.action.openCalendar": return "Open Calendar"
        case "calendar.action.authorizeShort": return "Authorize"
        case "calendar.permission.authorize": return "Allow Calendar Access"
        case "calendar.action.openSettings": return "System Settings"
        case "calendar.empty.clearShort": return "Clear Day"
        case "calendar.empty.dayClear": return "No meetings scheduled"
        case "calendar.mist.badge": return "Schedule Shielded"
        default: return key
        }
    }

    @MainActor
    private func renderRetinaImage<V: View>(_ view: V, size: CGSize) -> CGImage {
        let scale: CGFloat = 2.0
        let hosting = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
        hosting.frame = CGRect(origin: .zero, size: size)
        hosting.wantsLayer = true
        hosting.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        hosting.layoutSubtreeIfNeeded()

        let pixelW = Int(size.width * scale)
        let pixelH = Int(size.height * scale)
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixelW,
            pixelsHigh: pixelH,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            fatalError("Unable to allocate Retina bitmap rep")
        }
        rep.size = size
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        guard let cg = rep.cgImage else {
            fatalError("Unable to extract CGImage from bitmap rep")
        }
        return cg
    }

    private func writePNG(_ image: CGImage, to url: URL) throws {
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else {
            throw CocoaError(.fileWriteUnknown)
        }
    }
}
