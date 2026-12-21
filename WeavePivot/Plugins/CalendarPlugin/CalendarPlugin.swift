import CoreGraphics
import EventKit
import Foundation
import WeavePluginKit
import WeaveKernelCore
import WeaveServices

/// Decoupled host hooks for `CalendarPlugin` so it stays zero-UI and zero-sibling-coupling (`BKD-01`, `BKD-03`).
public struct CalendarPluginHostActions: Sendable {
    public var isMistEnabled: @Sendable () -> Bool
    public var localize: @Sendable (String) -> String
    public var openURL: @Sendable (URL) -> Void
    public var openCalendarApp: @Sendable () -> Void

    public init(
        isMistEnabled: @escaping @Sendable () -> Bool = { false },
        localize: @escaping @Sendable (String) -> String = { $0 },
        openURL: @escaping @Sendable (URL) -> Void = { _ in },
        openCalendarApp: @escaping @Sendable () -> Void = {}
    ) {
        self.isMistEnabled = isMistEnabled
        self.localize = localize
        self.openURL = openURL
        self.openCalendarApp = openCalendarApp
    }
}

/// Passive authorization mirror for local Apple Calendar (`EventKit`) access (`ADR-006`, `ADR-025`).
public enum CalendarAuthorizationState: String, Codable, Sendable, Equatable {
    case authorized
    case notDetermined
    case denied
    case restricted
}

/// Immutable value projection of one local calendar event (no `EKEvent` object retained across actors).
public struct CalendarAgendaItem: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let title: String
    public let startDate: Date
    public let endDate: Date
    public let isAllDay: Bool
    public let calendarTitle: String
    public let location: String?
    public let meetingURLString: String?
    public let calendarColorHex: String?

    public init(
        id: String,
        title: String,
        startDate: Date,
        endDate: Date,
        isAllDay: Bool = false,
        calendarTitle: String = "",
        location: String? = nil,
        meetingURLString: String? = nil,
        calendarColorHex: String? = nil
    ) {
        self.id = id
        self.title = title
        self.startDate = startDate
        self.endDate = endDate
        self.isAllDay = isAllDay
        self.calendarTitle = calendarTitle
        self.location = location
        self.meetingURLString = meetingURLString
        self.calendarColorHex = calendarColorHex
    }
}

/// Protocol boundary for local `EventKit` reads so unit tests & `--smoke` never touch system TCC prompts.
public protocol CalendarEventProviding: Sendable {
    func authorizationState() async -> CalendarAuthorizationState
    func requestAccess() async -> CalendarAuthorizationState
    func fetchEvents(from startDate: Date, to endDate: Date, includeAllDay: Bool) async -> [CalendarAgendaItem]
}

/// Live local-only Apple `EventKit` provider (`ADR-006`).
/// Lazily constructs `EKEventStore` only after authorization check or explicit user request.
public final class LiveEventKitCalendarProvider: @unchecked Sendable, CalendarEventProviding {
    private let lock = NSLock()
    private var cachedStore: EKEventStore?
    private var cachedStoreAuthorized = false

    public init() {}

    public func authorizationState() async -> CalendarAuthorizationState {
        Self.mapStatus(EKEventStore.authorizationStatus(for: .event))
    }

    public func requestAccess() async -> CalendarAuthorizationState {
        let store = ensureStore(isAuthorized: false)
        _ = try? await store.requestFullAccessToEvents()
        let next = Self.mapStatus(EKEventStore.authorizationStatus(for: .event))
        if next == .authorized {
            lock.withLock {
                store.reset()
                cachedStore = store
                cachedStoreAuthorized = true
            }
        }
        return next
    }

    public func fetchEvents(from startDate: Date, to endDate: Date, includeAllDay: Bool) async -> [CalendarAgendaItem] {
        guard Self.mapStatus(EKEventStore.authorizationStatus(for: .event)) == .authorized else {
            return []
        }
        let store = ensureStore(isAuthorized: true)
        let predicate = store.predicateForEvents(withStart: startDate, end: endDate, calendars: nil)
        let rawEvents = store.events(matching: predicate)
        return rawEvents
            .filter { includeAllDay || !$0.isAllDay }
            .sorted { lhs, rhs in
                if lhs.startDate != rhs.startDate { return lhs.startDate < rhs.startDate }
                return lhs.endDate < rhs.endDate
            }
            .map { event in
                let trimmedLocation = event.location?.trimmingCharacters(in: .whitespacesAndNewlines)
                let meetingURL = Self.extractSafeMeetingURL(
                    eventURL: event.url,
                    location: trimmedLocation,
                    notes: event.notes
                )
                let colorHex = event.calendar?.cgColor.flatMap { Self.hexString(from: $0) }
                return CalendarAgendaItem(
                    id: event.eventIdentifier ?? "\(event.startDate.timeIntervalSince1970)-\(event.title ?? "")",
                    title: (event.title?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 } ?? "Untitled",
                    startDate: event.startDate,
                    endDate: event.endDate,
                    isAllDay: event.isAllDay,
                    calendarTitle: event.calendar?.title ?? "",
                    location: (trimmedLocation?.isEmpty == false) ? trimmedLocation : nil,
                    meetingURLString: meetingURL,
                    calendarColorHex: colorHex
                )
            }
    }

    private func ensureStore(isAuthorized: Bool) -> EKEventStore {
        lock.withLock {
            if let cachedStore {
                if isAuthorized && !cachedStoreAuthorized {
                    cachedStore.reset()
                    cachedStoreAuthorized = true
                }
                return cachedStore
            }
            let created = EKEventStore()
            cachedStore = created
            cachedStoreAuthorized = isAuthorized
            return created
        }
    }

    private static func mapStatus(_ status: EKAuthorizationStatus) -> CalendarAuthorizationState {
        switch status {
        case .fullAccess:
            return .authorized
        case .notDetermined:
            return .notDetermined
        case .denied, .writeOnly:
            return .denied
        case .restricted:
            return .restricted
        @unknown default:
            return .notDetermined
        }
    }

    private static func hexString(from cgColor: CGColor) -> String? {
        guard let sRGB = CGColorSpace(name: CGColorSpace.sRGB),
              let converted = cgColor.converted(to: sRGB, intent: .defaultIntent, options: nil),
              let comps = converted.components,
              comps.count >= 3 else {
            return nil
        }
        let r = Int(round(max(0, min(1, comps[0])) * 255))
        let g = Int(round(max(0, min(1, comps[1])) * 255))
        let b = Int(round(max(0, min(1, comps[2])) * 255))
        return String(format: "#%02X%02X%02X", r, g, b)
    }

    private static let linkDetector: NSDataDetector? = try? NSDataDetector(
        types: NSTextCheckingResult.CheckingType.link.rawValue
    )

    static func extractSafeMeetingURL(eventURL: URL?, location: String?, notes: String?) -> String? {
        if let eventURL, eventURL.scheme?.lowercased() == "https" {
            return eventURL.absoluteString
        }
        guard let detector = Self.linkDetector else { return nil }
        let candidates = [location, notes].compactMap { $0 }
        for text in candidates where !text.isEmpty {
            let range = NSRange(text.startIndex..<text.endIndex, in: text)
            for match in detector.matches(in: text, options: [], range: range) {
                if let url = match.url, url.scheme?.lowercased() == "https" {
                    return url.absoluteString
                }
            }
        }
        return nil
    }
}

/// Deterministic zero-TCC mock provider for unit tests and `--smoke` offscreen UI proofs.
public actor MockCalendarEventProvider: CalendarEventProviding {
    private var state: CalendarAuthorizationState
    private var grantOnRequest: Bool
    private var events: [CalendarAgendaItem]

    public init(
        state: CalendarAuthorizationState = .notDetermined,
        grantOnRequest: Bool = true,
        events: [CalendarAgendaItem] = []
    ) {
        self.state = state
        self.grantOnRequest = grantOnRequest
        self.events = events
    }

    public func setState(_ next: CalendarAuthorizationState, events nextEvents: [CalendarAgendaItem]? = nil) {
        self.state = next
        if let nextEvents {
            self.events = nextEvents
        }
    }

    public func authorizationState() async -> CalendarAuthorizationState {
        state
    }

    public func requestAccess() async -> CalendarAuthorizationState {
        if state == .notDetermined {
            state = grantOnRequest ? .authorized : .denied
        }
        return state
    }

    public func fetchEvents(from startDate: Date, to endDate: Date, includeAllDay: Bool) async -> [CalendarAgendaItem] {
        guard state == .authorized else { return [] }
        return events
            .filter { item in
                guard includeAllDay || !item.isAllDay else { return false }
                return item.endDate >= startDate && item.startDate <= endDate
            }
            .sorted { lhs, rhs in
                if lhs.startDate != rhs.startDate { return lhs.startDate < rhs.startDate }
                return lhs.endDate < rhs.endDate
            }
    }
}

private actor CalendarPluginStateActor {
    var includeAllDay: Bool = true
    var lookaheadHours: Int = 24
    var showLunarDate: Bool = true
    var displayedMonthAnchor: Date?
    var selectedDayKey: String?
    var lastAuthorizationState: CalendarAuthorizationState = .notDetermined
    var lastEventCount: Int = 0
    var lastNextMeetingURL: String?
    var meetingURLsByEventID: [String: String] = [:]
    var revision: UInt64 = 1

    struct ConfigSnapshot: Sendable {
        let includeAllDay: Bool
        let lookaheadHours: Int
        let showLunarDate: Bool
        let displayedMonthAnchor: Date?
        let selectedDayKey: String?
        let revision: UInt64
    }

    func setIncludeAllDay(_ value: Bool) {
        includeAllDay = value
        revision &+= 1
    }

    func setLookaheadHours(_ value: Int) {
        lookaheadHours = max(1, min(72, value))
        revision &+= 1
    }

    func setShowLunarDate(_ value: Bool) {
        showLunarDate = value
        revision &+= 1
    }

    func shiftDisplayedMonth(by offset: Int, today: Date, calendar: Calendar) {
        let base = displayedMonthAnchor ?? CalendarAlmanac.startOfMonth(for: today, calendar: calendar)
        let shifted = CalendarAlmanac.shiftMonth(base, by: offset, calendar: calendar)
        let currentMonth = CalendarAlmanac.startOfMonth(for: today, calendar: calendar)
        if calendar.isDate(shifted, equalTo: currentMonth, toGranularity: .month) {
            displayedMonthAnchor = nil
            selectedDayKey = nil
        } else {
            displayedMonthAnchor = shifted
            selectedDayKey = CalendarAlmanac.dayKey(for: shifted, calendar: calendar)
        }
        revision &+= 1
    }

    func selectDay(key: String, today: Date, calendar: Calendar) {
        guard let target = CalendarAlmanac.date(fromDayKey: key, calendar: calendar) else { return }
        let targetMonth = CalendarAlmanac.startOfMonth(for: target, calendar: calendar)
        let currentMonth = CalendarAlmanac.startOfMonth(for: today, calendar: calendar)
        if calendar.isDate(target, inSameDayAs: today) {
            displayedMonthAnchor = nil
            selectedDayKey = nil
        } else {
            displayedMonthAnchor = calendar.isDate(targetMonth, equalTo: currentMonth, toGranularity: .month)
                ? nil
                : targetMonth
            selectedDayKey = key
        }
        revision &+= 1
    }

    func goToday() {
        displayedMonthAnchor = nil
        selectedDayKey = nil
        revision &+= 1
    }

    func resetTransientState() {
        displayedMonthAnchor = nil
        selectedDayKey = nil
        lastEventCount = 0
        lastNextMeetingURL = nil
        meetingURLsByEventID = [:]
        revision &+= 1
    }

    func bumpRevision() -> UInt64 {
        revision &+= 1
        return revision
    }

    func recordRender(
        authState: CalendarAuthorizationState,
        eventCount: Int,
        nextMeetingURL: String?,
        meetingURLs: [String: String],
        replaceMeetingURLs: Bool = true
    ) {
        lastAuthorizationState = authState
        lastEventCount = eventCount
        lastNextMeetingURL = nextMeetingURL
        if replaceMeetingURLs {
            meetingURLsByEventID = meetingURLs
        } else {
            for (eventID, url) in meetingURLs {
                meetingURLsByEventID[eventID] = url
            }
            if meetingURLsByEventID.count > 512 {
                meetingURLsByEventID = meetingURLs
            }
        }
    }

    func config() -> ConfigSnapshot {
        ConfigSnapshot(
            includeAllDay: includeAllDay,
            lookaheadHours: lookaheadHours,
            showLunarDate: showLunarDate,
            displayedMonthAnchor: displayedMonthAnchor,
            selectedDayKey: selectedDayKey,
            revision: revision
        )
    }

    func diagnostics() -> (auth: CalendarAuthorizationState, count: Int, includeAllDay: Bool, lookaheadHours: Int, showLunarDate: Bool) {
        (lastAuthorizationState, lastEventCount, includeAllDay, lookaheadHours, showLunarDate)
    }

    func currentNextMeetingURL() -> String? {
        lastNextMeetingURL
    }

    func meetingURL(forEventID eventID: String) -> String? {
        meetingURLsByEventID[eventID]
    }
}

/// 100% local offline Apple `EventKit` Calendar & Almanac built-in plugin — **月令 (Yueling)** (`ADR-025`).
/// Passive TCC check on render, explicit user-initiated authorization, zero polling timers, Mist Shield redacted.
public final class CalendarPlugin: @unchecked Sendable,
    WeavePlugin,
    IslandWidgetContributing,
    SettingsContributing,
    PluginSettingsObserving,
    DiagnosticContributing
{
    public static let pluginID = BuiltInPluginID.calendar
    public static let widgetID = "builtin.calendar.agenda"

    public let manifest: PluginManifest

    public let islandWidgets: [IslandWidgetDescriptor] = [
        IslandWidgetDescriptor(
            id: CalendarPlugin.widgetID,
            pluginID: CalendarPlugin.pluginID,
            displayNameKey: "calendar.widget.title",
            iconName: "calendar",
            supportedSizes: [.small1x1, .wide2x1, .tall1x2, .canvas2x2],
            defaultSize: .wide2x1,
            placement: .both,
            supportsDormantLiveWing: true,
            preferredCompartmentWidth: 620,
            preferredCompartmentHeight: 196,
            order: 20
        )
    ]

    public let settingsDescriptor = PluginSettingsDescriptor(
        pluginID: CalendarPlugin.pluginID,
        titleKey: "calendar.plugin.title",
        iconName: "calendar",
        order: 36,
        presentation: .declarative(
            PluginSettingsSchema(
                schemaVersion: 1,
                sections: [
                    PluginSettingSection(
                        id: "calendar.agenda",
                        titleKey: "calendar.settings.section",
                        fields: [
                            PluginSettingField(
                                id: "includeAllDayEvents",
                                titleKey: "calendar.settings.includeAllDay",
                                control: .toggle(defaultValue: true)
                            ),
                            PluginSettingField(
                                id: "showLunarDate",
                                titleKey: "calendar.settings.showLunarDate",
                                control: .toggle(defaultValue: true)
                            ),
                            PluginSettingField(
                                id: "lookaheadHours",
                                titleKey: "calendar.settings.lookahead",
                                control: .segmented(
                                    options: [
                                        PluginSettingOption(id: "12", titleKey: "calendar.settings.lookahead.12h"),
                                        PluginSettingOption(id: "24", titleKey: "calendar.settings.lookahead.24h"),
                                        PluginSettingOption(id: "48", titleKey: "calendar.settings.lookahead.48h")
                                    ],
                                    defaultOptionID: "24"
                                )
                            )
                        ]
                    )
                ]
            )
        )
    )

    private let provider: any CalendarEventProviding
    private let hostActions: CalendarPluginHostActions
    private let nowProvider: @Sendable () -> Date
    private let calendarProvider: @Sendable () -> Calendar
    private let stateActor = CalendarPluginStateActor()
    private let contextLock = NSLock()
    private var activeContext: PluginContext?

    public init(
        provider: any CalendarEventProviding = LiveEventKitCalendarProvider(),
        hostActions: CalendarPluginHostActions = CalendarPluginHostActions(),
        nowProvider: @escaping @Sendable () -> Date = { Date() },
        calendarProvider: @escaping @Sendable () -> Calendar = { CalendarAlmanac.gregorianCalendar() }
    ) {
        self.provider = provider
        self.hostActions = hostActions
        self.nowProvider = nowProvider
        self.calendarProvider = calendarProvider
        self.manifest = PluginManifest(
            id: Self.pluginID,
            displayNameKey: "calendar.plugin.title",
            summaryKey: "calendar.plugin.summary",
            iconName: "calendar",
            author: "Primordial Weave",
            category: .productivity,
            license: "Proprietary",
            version: "1.1.0",
            minKernelVersion: "0.1.0",
            minMacOSVersion: "26.0.0",
            tier: .builtInCore,
            trustLevel: .builtInCore,
            requiredCapabilities: [.pasteboardWrite],
            optionalCapabilities: [.calendarRead],
            activationEvents: [.onLaunch],
            canDisable: true
        )
    }

    public func activate(context: PluginContext) async throws {
        contextLock.withLock {
            activeContext = context
        }
        let includeAllDay = await context.services?.settings?.value(forKey: "includeAllDayEvents")?.boolValue ?? true
        let showLunarDate = await context.services?.settings?.value(forKey: "showLunarDate")?.boolValue ?? true
        let lookaheadRaw = await context.services?.settings?.value(forKey: "lookaheadHours")?.stringValue ?? "24"
        await stateActor.setIncludeAllDay(includeAllDay)
        await stateActor.setShowLunarDate(showLunarDate)
        await stateActor.setLookaheadHours(Int(lookaheadRaw) ?? 24)
    }

    public func deactivate() async {
        contextLock.withLock {
            activeContext = nil
        }
        await stateActor.resetTransientState()
    }

    public func handleSettingChanged(key: String, value: PluginSettingValue?) async {
        switch key {
        case "includeAllDayEvents":
            await stateActor.setIncludeAllDay(value?.boolValue ?? true)
        case "showLunarDate":
            await stateActor.setShowLunarDate(value?.boolValue ?? true)
        case "lookaheadHours":
            let hours = value?.stringValue.flatMap(Int.init) ?? 24
            await stateActor.setLookaheadHours(hours)
        default:
            break
        }
    }

    public func renderIslandWidget(
        widgetID: String,
        size: IslandWidgetSize,
        isCompartment: Bool,
        fieldValues: [String: PluginSettingValue]
    ) async -> JadeDeclarativeViewSnapshot {
        await renderIslandWidget(
            widgetID: widgetID,
            size: size,
            mode: .live,
            isCompartment: isCompartment,
            fieldValues: fieldValues
        )
    }

    public func renderIslandWidget(
        widgetID: String,
        size: IslandWidgetSize,
        mode: IslandWidgetRenderMode,
        isCompartment: Bool,
        fieldValues: [String: PluginSettingValue]
    ) async -> JadeDeclarativeViewSnapshot {
        await renderDeckSnapshot(
            size: size,
            mode: mode,
            isCompartment: isCompartment,
            controlCenterTileSize: nil,
            forceMistRedacted: false,
            fieldValues: fieldValues
        )
    }

    func renderDeckSnapshot(
        size: IslandWidgetSize,
        mode: IslandWidgetRenderMode,
        isCompartment: Bool,
        controlCenterTileSize: ControlCenterTileSize?,
        forceMistRedacted: Bool,
        fieldValues: [String: PluginSettingValue]
    ) async -> JadeDeclarativeViewSnapshot {
        let cfg = await stateActor.config()
        let layout = deckLayout(for: size, isCompartment: isCompartment)
        let now = nowProvider()
        let calendar = CalendarAlmanac.gregorianCalendar(from: calendarProvider())
        let isChinese = prefersChineseLocale()

        if forceMistRedacted {
            let model = buildDeckModel(
                layout: layout,
                status: .mistRedacted,
                now: now,
                calendar: calendar,
                isChinese: isChinese,
                cfg: cfg,
                allFetchedEvents: [],
                mistCountdownLabel: nil,
                isPreviewMode: mode == .preview,
                controlCenterTileSize: controlCenterTileSize
            )
            return JadeDeclarativeViewSnapshot(
                title: "calendar.widget.title",
                subtitle: "calendar.mist.badge",
                iconName: "calendar",
                nodes: [.calendarDeck(id: "calendar.deck", model: model)],
                revision: cfg.revision
            )
        }

        if mode == .preview {
            let previewEvents = buildPreviewEvents(now: now, calendar: calendar, isChinese: isChinese)
                .filter { cfg.includeAllDay || !$0.isAllDay }
            let model = buildDeckModel(
                layout: layout,
                status: .authorized,
                now: now,
                calendar: calendar,
                isChinese: isChinese,
                cfg: cfg,
                allFetchedEvents: previewEvents,
                mistCountdownLabel: nil,
                isPreviewMode: true,
                controlCenterTileSize: controlCenterTileSize
            )
            return JadeDeclarativeViewSnapshot(
                title: "calendar.widget.title",
                subtitle: model.monthTitle,
                iconName: "calendar",
                nodes: [.calendarDeck(id: "calendar.deck", model: model)],
                revision: cfg.revision
            )
        }

        let auth = await provider.authorizationState()
        switch auth {
        case .notDetermined:
            await stateActor.recordRender(authState: auth, eventCount: 0, nextMeetingURL: nil, meetingURLs: [:])
            let model = buildDeckModel(
                layout: layout,
                status: .notDetermined,
                now: now,
                calendar: calendar,
                isChinese: isChinese,
                cfg: cfg,
                allFetchedEvents: [],
                mistCountdownLabel: nil,
                isPreviewMode: false,
                controlCenterTileSize: controlCenterTileSize
            )
            return JadeDeclarativeViewSnapshot(
                title: "calendar.widget.title",
                subtitle: "calendar.status.needsAccess",
                iconName: "calendar",
                nodes: [.calendarDeck(id: "calendar.deck", model: model)],
                revision: cfg.revision
            )

        case .denied, .restricted:
            await stateActor.recordRender(authState: auth, eventCount: 0, nextMeetingURL: nil, meetingURLs: [:])
            let model = buildDeckModel(
                layout: layout,
                status: .denied,
                now: now,
                calendar: calendar,
                isChinese: isChinese,
                cfg: cfg,
                allFetchedEvents: [],
                mistCountdownLabel: nil,
                isPreviewMode: false,
                controlCenterTileSize: controlCenterTileSize
            )
            return JadeDeclarativeViewSnapshot(
                title: "calendar.widget.title",
                subtitle: "calendar.status.denied",
                iconName: "calendar",
                nodes: [.calendarDeck(id: "calendar.deck", model: model)],
                revision: cfg.revision
            )

        case .authorized:
            let needsMonthGrid = (layout == .tall1x2 || layout == .canvas2x2 || layout == .compartment)
            let monthAnchor = cfg.displayedMonthAnchor ?? CalendarAlmanac.startOfMonth(for: now, calendar: calendar)
            let todayStart = calendar.startOfDay(for: now)
            let todayEnd = calendar.date(byAdding: .day, value: 1, to: todayStart) ?? todayStart.addingTimeInterval(86_400)
            let lookaheadEnd = now.addingTimeInterval(Double(cfg.lookaheadHours) * 3600)

            let fetchStart: Date
            let fetchEnd: Date
            if needsMonthGrid {
                let grid = CalendarAlmanac.monthGrid(containing: monthAnchor, calendar: calendar)
                fetchStart = min(grid.gridStart, todayStart)
                fetchEnd = max(grid.gridEnd, lookaheadEnd)
            } else {
                fetchStart = todayStart
                fetchEnd = max(todayEnd, lookaheadEnd)
            }

            let fetched = await provider.fetchEvents(
                from: fetchStart,
                to: fetchEnd,
                includeAllDay: cfg.includeAllDay
            )

            let upcomingWindow = fetched.filter { $0.endDate > now && $0.startDate <= lookaheadEnd }

            if hostActions.isMistEnabled() {
                await stateActor.recordRender(
                    authState: auth,
                    eventCount: upcomingWindow.count,
                    nextMeetingURL: nil,
                    meetingURLs: [:],
                    replaceMeetingURLs: true
                )
                let nextTimed = upcomingWindow.first(where: { !$0.isAllDay })
                let safeETA = nextTimed.map { formatCountdown(for: $0, now: now, compact: false) }
                let model = buildDeckModel(
                    layout: layout,
                    status: .mistRedacted,
                    now: now,
                    calendar: calendar,
                    isChinese: isChinese,
                    cfg: cfg,
                    allFetchedEvents: [],
                    mistCountdownLabel: safeETA,
                    isPreviewMode: false,
                    controlCenterTileSize: controlCenterTileSize
                )
                return JadeDeclarativeViewSnapshot(
                    title: "calendar.widget.title",
                    subtitle: "calendar.mist.badge",
                    iconName: "calendar",
                    nodes: [.calendarDeck(id: "calendar.deck", model: model)],
                    revision: cfg.revision
                )
            }

            let nextMeeting = upcomingWindow.first(where: { !$0.isAllDay && $0.meetingURLString != nil })
                ?? fetched.first(where: { $0.endDate > now && $0.meetingURLString != nil })
            var urlMap: [String: String] = [:]
            for item in fetched {
                if let url = item.meetingURLString {
                    urlMap[item.id] = url
                }
            }

            await stateActor.recordRender(
                authState: auth,
                eventCount: upcomingWindow.count,
                nextMeetingURL: nextMeeting?.meetingURLString,
                meetingURLs: urlMap,
                replaceMeetingURLs: needsMonthGrid
            )

            let model = buildDeckModel(
                layout: layout,
                status: .authorized,
                now: now,
                calendar: calendar,
                isChinese: isChinese,
                cfg: cfg,
                allFetchedEvents: fetched,
                mistCountdownLabel: nil,
                isPreviewMode: false,
                controlCenterTileSize: controlCenterTileSize
            )
            return JadeDeclarativeViewSnapshot(
                title: "calendar.widget.title",
                subtitle: model.monthTitle,
                iconName: "calendar",
                nodes: [.calendarDeck(id: "calendar.deck", model: model)],
                revision: cfg.revision
            )
        }
    }

    public func handleIslandWidgetAction(
        _ event: JadeDeclarativeActionEvent,
        widgetID: String,
        size: IslandWidgetSize,
        isCompartment: Bool
    ) async -> JadeDeclarativeViewSnapshot? {
        let context = contextLock.withLock { activeContext }
        let now = nowProvider()
        let calendar = CalendarAlmanac.gregorianCalendar(from: calendarProvider())
        let actionID = event.actionID

        if actionID == "calendar.authorize" {
            let nextAuth = await provider.requestAccess()
            _ = await stateActor.bumpRevision()
            if nextAuth == .authorized {
                await context?.services?.feedback?.performHaptic(.confirmation)
            } else if nextAuth == .notDetermined {
                // If macOS TCC could not present the native consent prompt (e.g. suppressed or stale registration),
                // open Permission Center / System Settings -> Privacy -> Calendars instead of staying silent.
                await context?.services?.permissions?.openSystemSettings(for: .calendars)
            }
            return await renderIslandWidget(
                widgetID: widgetID,
                size: size,
                isCompartment: isCompartment,
                fieldValues: event.fieldValues
            )
        }

        if actionID == "calendar.openSettings" {
            await context?.services?.permissions?.openSystemSettings(for: .calendars)
            return await renderIslandWidget(
                widgetID: widgetID,
                size: size,
                isCompartment: isCompartment,
                fieldValues: event.fieldValues
            )
        }

        if actionID == "calendar.openCalendarApp" {
            hostActions.openCalendarApp()
            await context?.services?.feedback?.performHaptic(.alignment)
            return await renderIslandWidget(
                widgetID: widgetID,
                size: size,
                isCompartment: isCompartment,
                fieldValues: event.fieldValues
            )
        }

        if actionID == "calendar.copyMeetingLink" {
            if !hostActions.isMistEnabled(),
               let url = await stateActor.currentNextMeetingURL() {
                _ = await context?.services?.pasteboard?.writeText(url, currentHostOnly: false)
                await context?.services?.feedback?.showToast(
                    message: hostActions.localize("calendar.toast.linkCopied"),
                    tone: .success
                )
            }
            return await renderIslandWidget(
                widgetID: widgetID,
                size: size,
                isCompartment: isCompartment,
                fieldValues: event.fieldValues
            )
        }

        if actionID.hasPrefix("calendar.copyMeetingLink.") {
            if !hostActions.isMistEnabled() {
                let eventID = String(actionID.dropFirst("calendar.copyMeetingLink.".count))
                if let url = await stateActor.meetingURL(forEventID: eventID) {
                    _ = await context?.services?.pasteboard?.writeText(url, currentHostOnly: false)
                    await context?.services?.feedback?.showToast(
                        message: hostActions.localize("calendar.toast.linkCopied"),
                        tone: .success
                    )
                }
            }
            return await renderIslandWidget(
                widgetID: widgetID,
                size: size,
                isCompartment: isCompartment,
                fieldValues: event.fieldValues
            )
        }

        if actionID == "calendar.joinMeeting" || actionID.hasPrefix("calendar.joinMeeting.") {
            if !hostActions.isMistEnabled() {
                let targetString: String?
                if actionID.hasPrefix("calendar.joinMeeting.") {
                    let eventID = String(actionID.dropFirst("calendar.joinMeeting.".count))
                    targetString = await stateActor.meetingURL(forEventID: eventID)
                } else {
                    targetString = await stateActor.currentNextMeetingURL()
                }
                if let raw = targetString,
                   let url = URL(string: raw),
                   url.scheme?.lowercased() == "https" {
                    hostActions.openURL(url)
                    await context?.services?.feedback?.performHaptic(.confirmation)
                }
            }
            return await renderIslandWidget(
                widgetID: widgetID,
                size: size,
                isCompartment: isCompartment,
                fieldValues: event.fieldValues
            )
        }

        if actionID == "calendar.prevMonth" {
            await stateActor.shiftDisplayedMonth(by: -1, today: now, calendar: calendar)
            await context?.services?.feedback?.performHaptic(.alignment)
            return await renderIslandWidget(
                widgetID: widgetID,
                size: size,
                isCompartment: isCompartment,
                fieldValues: event.fieldValues
            )
        }

        if actionID == "calendar.nextMonth" {
            await stateActor.shiftDisplayedMonth(by: 1, today: now, calendar: calendar)
            await context?.services?.feedback?.performHaptic(.alignment)
            return await renderIslandWidget(
                widgetID: widgetID,
                size: size,
                isCompartment: isCompartment,
                fieldValues: event.fieldValues
            )
        }

        if actionID == "calendar.goToday" {
            await stateActor.goToday()
            await context?.services?.feedback?.performHaptic(.alignment)
            return await renderIslandWidget(
                widgetID: widgetID,
                size: size,
                isCompartment: isCompartment,
                fieldValues: event.fieldValues
            )
        }

        if actionID.hasPrefix("calendar.selectDay.") {
            let dayKey = String(actionID.dropFirst("calendar.selectDay.".count))
            await stateActor.selectDay(key: dayKey, today: now, calendar: calendar)
            await context?.services?.feedback?.performHaptic(.alignment)
            return await renderIslandWidget(
                widgetID: widgetID,
                size: size,
                isCompartment: isCompartment,
                fieldValues: event.fieldValues
            )
        }

        if actionID == "calendar.refresh" {
            _ = await stateActor.bumpRevision()
            await context?.services?.feedback?.performHaptic(.alignment)
            return await renderIslandWidget(
                widgetID: widgetID,
                size: size,
                isCompartment: isCompartment,
                fieldValues: event.fieldValues
            )
        }

        return nil
    }

    public func islandLiveWingSnapshot(widgetID: String) async -> IslandWidgetLiveWingSnapshot? {
        guard widgetID == Self.widgetID, !hostActions.isMistEnabled() else { return nil }
        let auth = await provider.authorizationState()
        guard auth == .authorized else { return nil }
        let now = nowProvider()
        let upcoming = await provider.fetchEvents(
            from: now,
            to: now.addingTimeInterval(35 * 60),
            includeAllDay: false
        ).filter { !$0.isAllDay && $0.endDate > now }
            .sorted { lhs, rhs in
                if lhs.startDate != rhs.startDate { return lhs.startDate < rhs.startDate }
                return lhs.endDate < rhs.endDate
            }
        guard let next = upcoming.first else { return nil }
        let deltaSeconds = next.startDate.timeIntervalSince(now)
        guard deltaSeconds <= 30 * 60 else { return nil }
        let isOngoing = deltaSeconds <= 0
        let minutes = max(1, Int(ceil(deltaSeconds / 60.0)))
        let rightLabel = isOngoing
            ? hostActions.localize("calendar.badge.now")
            : "\(minutes)m"
        return IslandWidgetLiveWingSnapshot(
            widgetID: Self.widgetID,
            iconName: "calendar",
            leftLabel: next.title,
            rightLabel: rightLabel,
            badgeCount: isOngoing ? nil : minutes,
            priority: 25
        )
    }

    public func diagnosticMetrics() async -> [String: String] {
        let diag = await stateActor.diagnostics()
        return [
            "authorizationState": diag.auth.rawValue,
            "upcomingEventCount": "\(diag.count)",
            "includeAllDayEvents": diag.includeAllDay ? "true" : "false",
            "showLunarDate": diag.showLunarDate ? "true" : "false",
            "lookaheadHours": "\(diag.lookaheadHours)"
        ]
    }

    // MARK: - Deck Model Builder

    private func deckLayout(for size: IslandWidgetSize, isCompartment: Bool) -> JadeCalendarDeckLayout {
        if isCompartment { return .compartment }
        switch size {
        case .small1x1: return .compact1x1
        case .wide2x1: return .wide2x1
        case .tall1x2: return .tall1x2
        case .canvas2x2: return .canvas2x2
        }
    }

    private func buildDeckModel(
        layout: JadeCalendarDeckLayout,
        status: JadeCalendarDeckStatus,
        now: Date,
        calendar: Calendar,
        isChinese: Bool,
        cfg: CalendarPluginStateActor.ConfigSnapshot,
        allFetchedEvents: [CalendarAgendaItem],
        mistCountdownLabel: String?,
        isPreviewMode: Bool,
        controlCenterTileSize: ControlCenterTileSize? = nil
    ) -> JadeCalendarDeckModel {
        let todayStart = calendar.startOfDay(for: now)
        let todayEnd = calendar.date(byAdding: .day, value: 1, to: todayStart) ?? todayStart.addingTimeInterval(86_400)
        let todayKey = CalendarAlmanac.dayKey(for: todayStart, calendar: calendar)
        let lookaheadEnd = now.addingTimeInterval(Double(cfg.lookaheadHours) * 3600)

        let selectedDate: Date = {
            if let key = cfg.selectedDayKey,
               let parsed = CalendarAlmanac.date(fromDayKey: key, calendar: calendar) {
                return parsed
            }
            return todayStart
        }()
        let selectedKey = CalendarAlmanac.dayKey(for: selectedDate, calendar: calendar)
        let isViewingToday = (selectedKey == todayKey)
        let monthAnchor = cfg.displayedMonthAnchor ?? CalendarAlmanac.startOfMonth(for: selectedDate, calendar: calendar)
        let showLunar = cfg.showLunarDate

        let monthTitle = CalendarAlmanac.monthTitle(
            for: monthAnchor,
            calendar: calendar,
            isChinese: isChinese,
            compact: layout == .tall1x2
        )
        let lunarSubtitle: String? = showLunar
            ? CalendarAlmanac.lunarMonthDay(for: selectedDate, timeZone: calendar.timeZone, includeGanZhiYear: layout == .compartment)
            : nil
        let todayWeekday = CalendarAlmanac.weekdayLabel(for: now, calendar: calendar, isChinese: isChinese)
        let todayDayNumber = "\(calendar.component(.day, from: now))"
        let todayMonthShort = CalendarAlmanac.monthShortLabel(for: now, calendar: calendar, isChinese: isChinese)
        let todayLunarShort: String? = showLunar
            ? CalendarAlmanac.lunarDayShort(for: now, timeZone: calendar.timeZone)
            : nil
        let todayWord = localizedOrFallback("calendar.action.today", fallback: isChinese ? "今天" : "Today")
        let selectedDayTitle = CalendarAlmanac.selectedDayTitle(
            for: selectedDate,
            today: todayStart,
            calendar: calendar,
            isChinese: isChinese,
            todayLabel: todayWord
        )
        let selectedDayLunar: String? = showLunar
            ? CalendarAlmanac.lunarMonthDay(for: selectedDate, timeZone: calendar.timeZone, includeGanZhiYear: false)
            : nil
        let weekOfYearLabel = CalendarAlmanac.weekOfYearLabel(for: selectedDate, calendar: calendar, isChinese: isChinese)
        let weekdaySymbols = CalendarAlmanac.weekdayHeaders(isChinese: isChinese)

        let visibleEvents: [CalendarAgendaItem]
        let dayCells: [JadeCalendarDeckDayCell]
        let spotlightItem: CalendarAgendaItem?
        let todayDotHexes: [String]
        let todayTotalCount: Int
        let todayRemainingCount: Int

        if status == .authorized {
            let todayEvents = allFetchedEvents.filter {
                CalendarAlmanac.eventIntersectsDay($0, dayStart: todayStart, dayEnd: todayEnd)
            }
            let upcomingLookahead = allFetchedEvents.filter { $0.endDate > now && $0.startDate <= lookaheadEnd }

            todayTotalCount = todayEvents.count
            todayRemainingCount = todayEvents.filter { $0.endDate > now }.count
            todayDotHexes = distinctAccentHexes(for: todayEvents, limit: 4)

            spotlightItem = upcomingLookahead.first(where: { !$0.isAllDay })
                ?? todayEvents.first(where: { !$0.isAllDay && $0.endDate > now })
                ?? upcomingLookahead.first

            if layout == .compact1x1 || layout == .wide2x1 {
                visibleEvents = mergedChronological(primary: upcomingLookahead, fallback: todayEvents)
                dayCells = []
            } else {
                let selectedEnd = calendar.date(byAdding: .day, value: 1, to: selectedDate)
                    ?? selectedDate.addingTimeInterval(86_400)
                let dayOnlyEvents = allFetchedEvents.filter {
                    CalendarAlmanac.eventIntersectsDay($0, dayStart: selectedDate, dayEnd: selectedEnd)
                }
                if isViewingToday {
                    visibleEvents = mergedChronological(primary: dayOnlyEvents, fallback: upcomingLookahead)
                } else {
                    visibleEvents = dayOnlyEvents
                }
                dayCells = buildDayCells(
                    monthAnchor: monthAnchor,
                    todayKey: todayKey,
                    selectedKey: selectedKey,
                    calendar: calendar,
                    events: allFetchedEvents,
                    includeLunar: showLunar && layout == .compartment
                )
            }
        } else {
            visibleEvents = []
            spotlightItem = nil
            todayDotHexes = []
            todayTotalCount = 0
            todayRemainingCount = 0
            if layout == .tall1x2 || layout == .canvas2x2 || layout == .compartment {
                dayCells = buildDayCells(
                    monthAnchor: monthAnchor,
                    todayKey: todayKey,
                    selectedKey: selectedKey,
                    calendar: calendar,
                    events: [],
                    includeLunar: showLunar && (layout == .compartment || layout == .canvas2x2)
                )
            } else {
                dayCells = []
            }
        }

        let deckEvents = visibleEvents.map { mapEvent($0, now: now, calendar: calendar, compactCountdown: layout == .compact1x1 || layout == .tall1x2) }
        let spotlightDeck = spotlightItem.map { mapEvent($0, now: now, calendar: calendar, compactCountdown: layout == .compact1x1) }

        return JadeCalendarDeckModel(
            layout: layout,
            status: status,
            title: "calendar.widget.title",
            monthTitle: monthTitle,
            lunarSubtitle: lunarSubtitle,
            todayWeekday: todayWeekday,
            todayDayNumber: todayDayNumber,
            todayMonthShort: todayMonthShort,
            todayLunarShort: todayLunarShort,
            selectedDayTitle: selectedDayTitle,
            selectedDayLunar: selectedDayLunar,
            weekOfYearLabel: weekOfYearLabel,
            weekdaySymbols: weekdaySymbols,
            dayCells: dayCells,
            events: deckEvents,
            spotlightEvent: spotlightDeck,
            mistCountdownLabel: mistCountdownLabel,
            todayDotHexes: todayDotHexes,
            todayTotalCount: todayTotalCount,
            todayRemainingCount: todayRemainingCount,
            isViewingToday: isViewingToday,
            isPreviewMode: isPreviewMode,
            controlCenterTileSize: controlCenterTileSize,
            snapshotEpoch: now.timeIntervalSince1970
        )
    }

    private func buildDayCells(
        monthAnchor: Date,
        todayKey: String,
        selectedKey: String,
        calendar: Calendar,
        events: [CalendarAgendaItem],
        includeLunar: Bool
    ) -> [JadeCalendarDeckDayCell] {
        let grid = CalendarAlmanac.monthGrid(containing: monthAnchor, calendar: calendar)
        let anchorMonth = calendar.component(.month, from: grid.monthStart)
        let anchorYear = calendar.component(.year, from: grid.monthStart)

        return grid.dayStarts.map { dayStart in
            let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart.addingTimeInterval(86_400)
            let key = CalendarAlmanac.dayKey(for: dayStart, calendar: calendar)
            let comps = calendar.dateComponents([.year, .month, .day], from: dayStart)
            let inCurrentMonth = (comps.month == anchorMonth && comps.year == anchorYear)
            let matching = events.filter { CalendarAlmanac.eventIntersectsDay($0, dayStart: dayStart, dayEnd: dayEnd) }
            let dots = distinctAccentHexes(for: matching, limit: 3)
            let lunar: String? = includeLunar
                ? CalendarAlmanac.lunarDayShort(for: dayStart, timeZone: calendar.timeZone)
                : nil

            return JadeCalendarDeckDayCell(
                id: key,
                dayNumber: comps.day ?? 1,
                lunarShort: lunar,
                isCurrentMonth: inCurrentMonth,
                isToday: key == todayKey,
                isSelected: key == selectedKey,
                isWeekend: CalendarAlmanac.isWeekend(dayStart, calendar: calendar),
                dotHexes: dots
            )
        }
    }

    private func mapEvent(_ item: CalendarAgendaItem, now: Date, calendar: Calendar, compactCountdown: Bool) -> JadeCalendarDeckEvent {
        let isOngoing = !item.isAllDay && item.startDate <= now && item.endDate > now
        let isPast = !item.isAllDay && item.endDate <= now
        let progress: Double? = {
            guard isOngoing else { return nil }
            let total = item.endDate.timeIntervalSince(item.startDate)
            guard total > 1 else { return nil }
            let elapsed = now.timeIntervalSince(item.startDate)
            return max(0.03, min(1.0, elapsed / total))
        }()
        let dayFraction: Double? = {
            guard !item.isAllDay else { return nil }
            let dayStart = calendar.startOfDay(for: item.startDate)
            let secs = max(0, min(86_400, item.startDate.timeIntervalSince(dayStart)))
            return secs / 86_400.0
        }()
        let timeLabel: String
        let endTimeLabel: String?
        if item.isAllDay {
            timeLabel = hostActions.localize("calendar.allDay")
            endTimeLabel = nil
        } else {
            timeLabel = formatClockTime(item.startDate)
            endTimeLabel = formatClockTime(item.endDate)
        }
        let countdown: String? = (isPast || item.isAllDay)
            ? nil
            : formatCountdown(for: item, now: now, compact: compactCountdown)

        return JadeCalendarDeckEvent(
            id: item.id,
            title: item.title,
            calendarTitle: item.calendarTitle,
            accentHex: item.calendarColorHex ?? fallbackHex(forCalendarTitle: item.calendarTitle),
            timeLabel: timeLabel,
            endTimeLabel: endTimeLabel,
            countdownLabel: countdown,
            location: item.location,
            meetingURL: item.meetingURLString,
            isAllDay: item.isAllDay,
            isOngoing: isOngoing,
            isPast: isPast,
            progress: progress,
            startEpoch: item.isAllDay ? nil : item.startDate.timeIntervalSince1970,
            endEpoch: item.isAllDay ? nil : item.endDate.timeIntervalSince1970,
            dayFraction: dayFraction
        )
    }

    private func mergedChronological(
        primary: [CalendarAgendaItem],
        fallback: [CalendarAgendaItem]
    ) -> [CalendarAgendaItem] {
        var seen: Set<String> = []
        var merged: [CalendarAgendaItem] = []
        for item in primary + fallback {
            if seen.insert(item.id).inserted {
                merged.append(item)
            }
        }
        return merged.sorted { lhs, rhs in
            if lhs.isAllDay != rhs.isAllDay { return lhs.isAllDay }
            if lhs.startDate != rhs.startDate { return lhs.startDate < rhs.startDate }
            return lhs.endDate < rhs.endDate
        }
    }

    private func distinctAccentHexes(for events: [CalendarAgendaItem], limit: Int) -> [String] {
        var result: [String] = []
        for event in events {
            let hex = event.calendarColorHex ?? fallbackHex(forCalendarTitle: event.calendarTitle)
            if !result.contains(hex) {
                result.append(hex)
                if result.count >= limit { break }
            }
        }
        return result
    }

    private func fallbackHex(forCalendarTitle title: String) -> String {
        let palette = ["#57B89A", "#E2BC72", "#6FA3D8", "#D97B72", "#9D88D6"]
        guard !title.isEmpty else { return palette[0] }
        let hash = title.unicodeScalars.reduce(0) { ($0 &* 31) &+ Int($1.value) }
        return palette[abs(hash) % palette.count]
    }

    private func buildPreviewEvents(now: Date, calendar: Calendar, isChinese: Bool) -> [CalendarAgendaItem] {
        let todayStart = calendar.startOfDay(for: now)
        let plus2Days = calendar.date(byAdding: .day, value: 2, to: todayStart) ?? todayStart
        let plus4Days = calendar.date(byAdding: .day, value: 4, to: todayStart) ?? todayStart
        let minus2Days = calendar.date(byAdding: .day, value: -2, to: todayStart) ?? todayStart

        return [
            CalendarAgendaItem(
                id: "preview-all-day",
                title: isChinese ? "玉琢季发布周" : "Jade Release Week",
                startDate: todayStart,
                endDate: todayStart.addingTimeInterval(24 * 3600),
                isAllDay: true,
                calendarTitle: isChinese ? "里程碑" : "Milestone",
                calendarColorHex: "#E2BC72"
            ),
            CalendarAgendaItem(
                id: "preview-1",
                title: isChinese ? "设计系统评审" : "Design System Review",
                startDate: now.addingTimeInterval(15 * 60),
                endDate: now.addingTimeInterval(60 * 60),
                isAllDay: false,
                calendarTitle: isChinese ? "工作" : "Studio",
                location: isChinese ? "青玉工坊 A" : "Jade Studio A",
                meetingURLString: "https://meet.example.com/yueling-design",
                calendarColorHex: "#57B89A"
            ),
            CalendarAgendaItem(
                id: "preview-2",
                title: isChinese ? "产品迭代同步" : "Sprint Sync",
                startDate: now.addingTimeInterval(135 * 60),
                endDate: now.addingTimeInterval(180 * 60),
                isAllDay: false,
                calendarTitle: isChinese ? "团队" : "Team",
                meetingURLString: "https://meet.example.com/yueling-sprint",
                calendarColorHex: "#6FA3D8"
            ),
            CalendarAgendaItem(
                id: "preview-3",
                title: isChinese ? "动效体验走查" : "Motion QA Walkthrough",
                startDate: now.addingTimeInterval(240 * 60),
                endDate: now.addingTimeInterval(285 * 60),
                isAllDay: false,
                calendarTitle: isChinese ? "个人" : "Personal",
                calendarColorHex: "#D97B72"
            ),
            CalendarAgendaItem(
                id: "preview-other-1",
                title: isChinese ? "架构例会" : "Architecture Sync",
                startDate: plus2Days.addingTimeInterval(10 * 3600),
                endDate: plus2Days.addingTimeInterval(11 * 3600),
                isAllDay: false,
                calendarTitle: isChinese ? "工作" : "Studio",
                calendarColorHex: "#57B89A"
            ),
            CalendarAgendaItem(
                id: "preview-other-2",
                title: isChinese ? "用户访谈" : "User Interview",
                startDate: plus4Days.addingTimeInterval(15 * 3600),
                endDate: plus4Days.addingTimeInterval(16 * 3600),
                isAllDay: false,
                calendarTitle: isChinese ? "团队" : "Team",
                calendarColorHex: "#6FA3D8"
            ),
            CalendarAgendaItem(
                id: "preview-other-3",
                title: isChinese ? "周度复盘" : "Weekly Retro",
                startDate: minus2Days.addingTimeInterval(16 * 3600),
                endDate: minus2Days.addingTimeInterval(17 * 3600),
                isAllDay: false,
                calendarTitle: isChinese ? "个人" : "Personal",
                calendarColorHex: "#E2BC72"
            )
        ]
    }

    private func prefersChineseLocale() -> Bool {
        let probe = hostActions.localize("calendar.widget.title")
        if probe != "calendar.widget.title" {
            return probe.unicodeScalars.contains { scalar in
                (0x4E00...0x9FFF).contains(scalar.value)
            }
        }
        return Locale.preferredLanguages.first?.lowercased().hasPrefix("zh") ?? true
    }

    private func localizedOrFallback(_ key: String, fallback: String) -> String {
        let resolved = hostActions.localize(key)
        return resolved == key ? fallback : resolved
    }

    private func formatClockTime(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = calendarProvider().timeZone
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }

    private func formatCountdown(for item: CalendarAgendaItem, now: Date, compact: Bool) -> String {
        if item.startDate <= now && item.endDate > now {
            if compact {
                return localizedOrFallback("calendar.badge.now", fallback: "Live")
            }
            let remaining = max(1, Int(ceil(item.endDate.timeIntervalSince(now) / 60.0)))
            let nowText = localizedOrFallback("calendar.badge.now", fallback: "Live")
            return "\(nowText) · \(remaining)m"
        }
        let deltaSeconds = max(0, item.startDate.timeIntervalSince(now))
        let minutes = Int(ceil(deltaSeconds / 60.0))
        if minutes < 60 {
            if compact {
                return "\(max(1, minutes))m"
            }
            let template = hostActions.localize("calendar.badge.inMinutes")
            if template == "calendar.badge.inMinutes" {
                return "\(max(1, minutes))m"
            }
            return String(format: template, max(1, minutes))
        }
        let hours = Int(round(deltaSeconds / 3600.0))
        if hours < 24 {
            if compact {
                return "\(max(1, hours))h"
            }
            let template = hostActions.localize("calendar.badge.inHours")
            if template == "calendar.badge.inHours" {
                return "\(max(1, hours))h"
            }
            return String(format: template, max(1, hours))
        }
        let days = max(1, Int(round(deltaSeconds / 86_400.0)))
        return "\(days)d"
    }
}
