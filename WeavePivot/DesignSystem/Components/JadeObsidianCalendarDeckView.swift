import SwiftUI
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

/// Horological Astronomical Calendar & Meridian Instrument (`错金浑天月相仪 × 子午金轨 × 临会黄铜推闩`)
/// for **月令 (Yueling / CalendarPlugin)** across:
/// - **Island 4-Size Bento Matrix** (`1×1`, `2×1`, `1×2`, `2×2` · Obsidian Gold CNC Lacquer)
/// - **Independent Notch-Fused Compartment** (`State 01` Meridian Overview ↔ `State 02` Imminent Meeting Eclipse Lock)
/// - **Menu Bar Control Center** (`2×2` Moonphase Card · `4×2` Horizontal Meridian Bar · `Mist Eclipse Iris Shutter`)
///
/// Philosophy: *"Object is Control, Deformation is State"* — zero red-top calendar icons, zero flat event pills,
/// zero standard join buttons, full offline no-permission & Mist Shield fidelity, and strict `0 fps` idle (`MOT-01..12`).
public struct JadeObsidianCalendarDeckView: View {
    public let pluginID: String
    public let surfaceID: String
    public let model: JadeCalendarDeckModel
    public let crownColor: Color
    public let compactControlCenterCard: Bool
    public let initialEclipseLock: Bool
    public let initialExpandedMonth: Bool
    public let resolveText: (String) -> String
    public let onAction: @MainActor (JadeDeclarativeActionEvent) -> Void

    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @Environment(\.accessibilityReduceTransparency) var reduceTransparency
    @Environment(\.jadeSurfacePalette) var surfacePalette
    @Environment(\.colorScheme) var colorScheme
    @Environment(\.jadeAccentMaterial) var accentMaterial
    @Environment(\.islandSurfaceStyle) var islandSurfaceStyle
    @Environment(\.jadeWarmTabActivity) var warmTabActivity

    @State var isCompactFlipped: Bool = false
    @State var isDeckHovered: Bool = false
    @State var hoveredDayID: String?
    @State var hoveredEventID: String?
    @State var manualEclipseEventID: String?
    @State var isMonthDrawerExpanded: Bool
    @State var liveClockEpoch: Double
    @State var didDismissAutoEclipseForID: String?

    public init(
        pluginID: String,
        surfaceID: String,
        model: JadeCalendarDeckModel,
        crownColor: Color = JadeObsidianPalette.champagne,
        compactControlCenterCard: Bool = false,
        initialEclipseLock: Bool = false,
        initialExpandedMonth: Bool = false,
        resolveText: @escaping (String) -> String,
        onAction: @escaping @MainActor (JadeDeclarativeActionEvent) -> Void
    ) {
        self.pluginID = pluginID
        self.surfaceID = surfaceID
        self.model = model
        self.crownColor = crownColor
        self.compactControlCenterCard = compactControlCenterCard
        self.initialEclipseLock = initialEclipseLock
        self.initialExpandedMonth = initialExpandedMonth
        self.resolveText = resolveText
        self.onAction = onAction
        let seedEpoch = model.snapshotEpoch ?? Date().timeIntervalSince1970
        self._liveClockEpoch = State(initialValue: seedEpoch)
        self._isMonthDrawerExpanded = State(initialValue: initialExpandedMonth)
        if initialEclipseLock {
            let lockedID = model.spotlightEvent?.id
                ?? model.events.first(where: { $0.meetingURL != nil })?.id
                ?? model.events.first?.id
            self._manualEclipseEventID = State(initialValue: lockedID)
        } else {
            self._manualEclipseEventID = State(initialValue: nil)
        }
    }

    // MARK: - Testable Astronomical & State Helpers (Pure, Zero-Timer, Offline)

    /// Computes normalized lunar cycle phase in `[0.0, 1.0)` where `0.0` is New Moon (`初一`),
    /// `0.25` is First Quarter (`初八`), `0.50` is Full Moon (`十五`/`十六`), and `0.75` is Last Quarter (`廿三`).
    public static func lunarPhaseFraction(lunarLabel: String?, fallbackDate: Date = Date()) -> Double {
        if let label = lunarLabel, let parsedDay = parseChineseLunarDay(from: label) {
            return normalizedLunarPhase(dayOfMonth: parsedDay)
        }
        let chinese = Calendar(identifier: .chinese)
        let day = chinese.component(.day, from: fallbackDate)
        return normalizedLunarPhase(dayOfMonth: day)
    }

    /// Computes quiet daytime solar progress in `[0.06, 0.96]` for the resting celestial meridian arc.
    /// Evaluated once per view snapshot with zero idle timers (`0 fps` idle).
    public static func solarDayProgress(for date: Date = Date(), calendar: Calendar = .current) -> Double {
        let start = calendar.startOfDay(for: date)
        let elapsed = max(0, date.timeIntervalSince(start))
        let ratio = elapsed / 86_400.0
        return max(0.06, min(0.96, ratio))
    }

    /// Lightweight offline day descriptor for the `2×1` pure-calendar week strip (zero permissions, zero timers).
    public struct OfflineWeekDay: Identifiable, Sendable, Equatable {
        public let id: String
        public let weekdayShort: String
        public let dayNumber: Int
        public let isToday: Bool
        public let isWeekend: Bool
    }

    /// Returns whether the `1×1` Lunar Astrolabe tile flips on tap.
    /// Always enabled: authorized tiles flip to today's schedule, while no-permission tiles flip to a centered
    /// Authorize / System Settings latch without cluttering the front astrolabe dial.
    public static func compact1x1AllowsFlip(model: JadeCalendarDeckModel) -> Bool {
        true
    }

    /// Computes a 7-day Monday-first offline week strip around `referenceDate` for the `2×1` no-permission calendar card.
    public static func currentWeekStrip(
        for referenceDate: Date = Date(),
        weekdaySymbols: [String] = [],
        calendar: Calendar = .current
    ) -> [OfflineWeekDay] {
        let startOfToday = calendar.startOfDay(for: referenceDate)
        let weekday = calendar.component(.weekday, from: startOfToday)
        let offsetFromMonday = (weekday + 5) % 7
        guard let monday = calendar.date(byAdding: .day, value: -offsetFromMonday, to: startOfToday) else {
            return []
        }
        let fallbackSymbols = ["一", "二", "三", "四", "五", "六", "日"]
        let symbols = weekdaySymbols.count == 7 ? weekdaySymbols : fallbackSymbols
        return (0..<7).compactMap { index in
            guard let date = calendar.date(byAdding: .day, value: index, to: monday) else { return nil }
            let dayNum = calendar.component(.day, from: date)
            let isToday = calendar.isDate(date, inSameDayAs: startOfToday)
            let isWeekend = index >= 5
            return OfflineWeekDay(
                id: "week-\(index)-\(dayNum)",
                weekdayShort: symbols[index],
                dayNumber: dayNum,
                isToday: isToday,
                isWeekend: isWeekend
            )
        }
    }

    /// Returns an event that qualifies for automatic **State 02 (Imminent Meeting Eclipse Lock)**:
    /// starting within `≤ 5 minutes` (300 s) OR currently ongoing with a joinable `meetingURL`.
    public static func imminentMeetingEvent(
        in model: JadeCalendarDeckModel,
        nowEpoch: Double
    ) -> JadeCalendarDeckEvent? {
        guard model.status == .authorized, model.isViewingToday else { return nil }
        var candidates: [JadeCalendarDeckEvent] = []
        if let spotlight = model.spotlightEvent {
            candidates.append(spotlight)
        }
        for event in model.events where !candidates.contains(where: { $0.id == event.id }) {
            candidates.append(event)
        }
        for event in candidates where !event.isAllDay && !event.isPast {
            if let start = event.startEpoch {
                let remaining = start - nowEpoch
                if remaining >= 0 && remaining <= 300 {
                    return event
                }
            }
            if event.isOngoing, let url = event.meetingURL, !url.isEmpty {
                return event
            }
        }
        return nil
    }

    /// Formats remaining seconds into watchmaker `MM:SS` (`04:12`) for the Eclipse Lock plaque.
    public static func formattedCountdownMMSS(secondsRemaining: Int) -> String {
        let clamped = max(0, secondsRemaining)
        let mins = clamped / 60
        let secs = clamped % 60
        return String(format: "%02d:%02d", mins, secs)
    }

    private static func normalizedLunarPhase(dayOfMonth: Int) -> Double {
        let clamped = max(1, min(30, dayOfMonth))
        let fraction = Double(clamped - 1) / 29.53059
        return max(0.0, min(0.999, fraction))
    }

    private static func parseChineseLunarDay(from label: String) -> Int? {
        let tokens: [(String, Int)] = [
            ("三十", 30),
            ("廿九", 29), ("廿八", 28), ("廿七", 27), ("廿六", 26), ("廿五", 25),
            ("廿四", 24), ("廿三", 23), ("廿二", 22), ("廿一", 21), ("二十", 20),
            ("十九", 19), ("十八", 18), ("十七", 17), ("十六", 16), ("十五", 15),
            ("十四", 14), ("十三", 13), ("十二", 12), ("十一", 11),
            ("初十", 10), ("初九", 9), ("初八", 8), ("初七", 7), ("初六", 6),
            ("初五", 5), ("初四", 4), ("初三", 3), ("初二", 2), ("初一", 1)
        ]
        for (token, day) in tokens where label.contains(token) {
            return day
        }
        return nil
    }

    // MARK: - Resolved Material & Astronomical State

    var deckPalette: JadeDeckPalette {
        JadeDeckPalette.resolve(
            surfacePalette: surfacePalette,
            colorScheme: colorScheme,
            accentMaterial: accentMaterial,
            reduceTransparency: reduceTransparency,
            islandSurfaceStyle: islandSurfaceStyle
        )
    }

    var instrumentStyle: YuelingInstrumentStyle {
        YuelingInstrumentStyle.resolve(
            deckPalette: deckPalette,
            islandSurfaceStyle: islandSurfaceStyle,
            forceCeladon: compactControlCenterCard,
            reduceTransparency: reduceTransparency
        )
    }

    var activeLunarPhase: Double {
        Self.lunarPhaseFraction(
            lunarLabel: model.selectedDayLunar ?? model.todayLunarShort ?? model.lunarSubtitle,
            fallbackDate: Date(timeIntervalSince1970: model.snapshotEpoch ?? Date().timeIntervalSince1970)
        )
    }

    var activeSolarProgress: Double {
        let ref = Date(timeIntervalSince1970: model.snapshotEpoch ?? Date().timeIntervalSince1970)
        return Self.solarDayProgress(for: ref)
    }

    var resolvedDayNumber: String {
        if !model.todayDayNumber.isEmpty {
            return model.todayDayNumber
        }
        let day = Calendar.current.component(.day, from: Date(timeIntervalSince1970: model.snapshotEpoch ?? Date().timeIntervalSince1970))
        return "\(day)"
    }

    var resolvedMonthShort: String {
        if !model.todayMonthShort.isEmpty {
            return model.todayMonthShort
        }
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM"
        return formatter.string(from: Date(timeIntervalSince1970: model.snapshotEpoch ?? Date().timeIntervalSince1970)).uppercased()
    }

    var timedEvents: [JadeCalendarDeckEvent] {
        model.events.filter { !$0.isAllDay }
    }

    var displayAgendaEvents: [JadeCalendarDeckEvent] {
        let timed = timedEvents
        if !timed.isEmpty { return timed }
        return model.events
    }

    var meetingDayFractions: [Double] {
        let fracs = displayAgendaEvents.compactMap(\.dayFraction)
        if !fracs.isEmpty { return fracs }
        // Deterministic fallback derived from HH:mm labels if snapshot came from a synthetic fixture
        return displayAgendaEvents.compactMap { Self.parseDayFraction(from: $0.timeLabel) }
    }

    static func parseDayFraction(from timeLabel: String) -> Double? {
        let parts = timeLabel.split(separator: ":")
        guard parts.count == 2,
              let hour = Double(parts[0].trimmingCharacters(in: .whitespaces)),
              let minute = Double(parts[1].trimmingCharacters(in: .whitespaces)),
              hour >= 0, hour < 24, minute >= 0, minute < 60 else {
            return nil
        }
        return (hour * 3600 + minute * 60) / 86_400.0
    }

    var isNoPermissionState: Bool {
        model.status == .notDetermined || model.status == .denied
    }

    /// Resolves the currently active Eclipse Lock target event (manual selection OR auto imminent ≤ 5 min).
    var activeEclipseEvent: JadeCalendarDeckEvent? {
        guard model.layout == .compartment, model.status == .authorized else { return nil }
        if let manualID = manualEclipseEventID {
            if let match = model.events.first(where: { $0.id == manualID }) {
                return match
            }
            if let spot = model.spotlightEvent, spot.id == manualID {
                return spot
            }
        }
        if let auto = Self.imminentMeetingEvent(in: model, nowEpoch: liveClockEpoch),
           didDismissAutoEclipseForID != auto.id {
            return auto
        }
        return nil
    }

    var eclipseCountdownDisplay: String {
        guard let target = activeEclipseEvent else { return "00:00" }
        if let start = target.startEpoch {
            let remaining = Int((start - liveClockEpoch).rounded(.down))
            if remaining > 0 {
                return Self.formattedCountdownMMSS(secondsRemaining: remaining)
            }
            if let end = target.endEpoch {
                let left = Int((end - liveClockEpoch).rounded(.down))
                if left > 0 {
                    return Self.formattedCountdownMMSS(secondsRemaining: left)
                }
            }
        }
        if let badge = target.countdownLabel, !badge.isEmpty {
            return badge
        }
        return target.timeLabel
    }

    // MARK: - Body Dispatch

    public var body: some View {
        let activeEclipse = activeEclipseEvent
        let shouldTickCountdown = activeEclipse != nil
            && !model.isPreviewMode
            && !initialEclipseLock
            && warmTabActivity.isActive

        Group {
            if compactControlCenterCard {
                YuelingControlCenterDeckView(
                    model: model,
                    tileSize: model.controlCenterTileSize ?? (model.layout == .wide2x1 ? .wide4x2 : .card2x2),
                    style: instrumentStyle,
                    lunarPhase: activeLunarPhase,
                    solarProgress: activeSolarProgress,
                    dayNumber: resolvedDayNumber,
                    monthShort: resolvedMonthShort,
                    agendaEvents: displayAgendaEvents,
                    meetingFractions: meetingDayFractions,
                    reduceMotion: reduceMotion,
                    resolveText: resolveText,
                    onJoinEvent: { joinOrOpen($0) },
                    onAuthorize: { triggerPermissionAction() },
                    onOpenCalendar: { dispatch(model.openCalendarAppActionID) }
                )
            } else if model.layout == .compartment {
                YuelingCompartmentDeckView(
                    model: model,
                    style: instrumentStyle,
                    lunarPhase: activeLunarPhase,
                    solarProgress: activeSolarProgress,
                    dayNumber: resolvedDayNumber,
                    agendaEvents: displayAgendaEvents,
                    meetingFractions: meetingDayFractions,
                    activeEclipseEvent: activeEclipse,
                    eclipseCountdownText: eclipseCountdownDisplay,
                    isMonthDrawerExpanded: $isMonthDrawerExpanded,
                    reduceMotion: reduceMotion,
                    resolveText: resolveText,
                    onEngageEclipse: { event in
                        withAnimation(JadeMotion.resolve(JadeMotion.tactile, reduceMotion: reduceMotion)) {
                            didDismissAutoEclipseForID = nil
                            manualEclipseEventID = event.id
                        }
                    },
                    onDismissEclipse: {
                        withAnimation(JadeMotion.resolve(JadeMotion.tactile, reduceMotion: reduceMotion)) {
                            if let auto = Self.imminentMeetingEvent(in: model, nowEpoch: liveClockEpoch) {
                                didDismissAutoEclipseForID = auto.id
                            }
                            manualEclipseEventID = nil
                        }
                    },
                    onJoinEvent: { joinOrOpen($0) },
                    onSelectDay: { dispatch("\(model.selectDayActionPrefix)\($0)") },
                    onPrevMonth: { dispatch(model.prevMonthActionID) },
                    onNextMonth: { dispatch(model.nextMonthActionID) },
                    onGoToday: { dispatch(model.goTodayActionID) },
                    onAuthorize: { triggerPermissionAction() },
                    onOpenCalendar: { dispatch(model.openCalendarAppActionID) },
                    onRefresh: { dispatch(model.refreshActionID) }
                )
            } else {
                bentoBody
            }
        }
        .onChange(of: model.status) { _, newStatus in
            if newStatus == .mistRedacted {
                isCompactFlipped = false
                manualEclipseEventID = nil
            }
        }
        .onChange(of: model.snapshotEpoch) { _, nextEpoch in
            if let nextEpoch {
                liveClockEpoch = nextEpoch
            }
        }
        .task(id: shouldTickCountdown) {
            // Window-scoped 1s live MM:SS countdown ONLY while State 02 Eclipse Lock is actively displayed (0% idle CPU).
            guard shouldTickCountdown else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { break }
                liveClockEpoch = Date().timeIntervalSince1970
            }
        }
        .onHover { hovering in
            JadeScrollActivity.shared.applyHover(hovering, to: &isDeckHovered)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(resolveText(model.title))
    }

    // MARK: - Action Dispatchers

    func triggerPermissionAction() {
        if model.status == .denied {
            dispatch(model.openSettingsActionID)
        } else {
            dispatch(model.authorizeActionID)
        }
    }

    func joinOrOpen(_ event: JadeCalendarDeckEvent?) {
        guard let event else {
            dispatch(model.openCalendarAppActionID)
            return
        }
        if let url = event.meetingURL, !url.isEmpty {
            dispatch("\(model.joinMeetingActionPrefix)\(event.id)")
        } else {
            dispatch(model.openCalendarAppActionID)
        }
    }

    func dispatch(_ actionID: String) {
        guard !model.isPreviewMode else { return }
        onAction(
            JadeDeclarativeActionEvent(
                pluginID: pluginID,
                surfaceID: surfaceID,
                actionID: actionID
            )
        )
    }
}
