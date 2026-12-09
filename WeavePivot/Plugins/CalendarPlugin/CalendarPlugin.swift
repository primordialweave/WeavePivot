import EventKit
import Foundation
import WeavePluginKit
import WeaveKernelCore
import WeaveServices
import WeaveMediaUI

/// Decoupled host hooks for `CalendarPlugin` so it stays zero-UI and zero-sibling-coupling (`BKD-01`, `BKD-03`).
public struct CalendarPluginHostActions: Sendable {
    public var isMistEnabled: @Sendable () -> Bool
    public var localize: @Sendable (String) -> String

    public init(
        isMistEnabled: @escaping @Sendable () -> Bool = { false },
        localize: @escaping @Sendable (String) -> String = { $0 }
    ) {
        self.isMistEnabled = isMistEnabled
        self.localize = localize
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

    public init(
        id: String,
        title: String,
        startDate: Date,
        endDate: Date,
        isAllDay: Bool = false,
        calendarTitle: String = "",
        location: String? = nil,
        meetingURLString: String? = nil
    ) {
        self.id = id
        self.title = title
        self.startDate = startDate
        self.endDate = endDate
        self.isAllDay = isAllDay
        self.calendarTitle = calendarTitle
        self.location = location
        self.meetingURLString = meetingURLString
    }
}

/// Protocol abstraction isolating `EventKit` for 100% offline deterministic unit tests & `--smoke` (`BKD-01`, `TST-01`).
public protocol CalendarEventProviding: Sendable {
    func authorizationState() async -> CalendarAuthorizationState
    /// Must ONLY be called inside an explicit user-initiated action (never on launch or render).
    func requestAccess() async -> CalendarAuthorizationState
    func fetchEvents(from startDate: Date, to endDate: Date, includeAllDay: Bool) async -> [CalendarAgendaItem]
}

/// Production on-device `EventKit` calendar reader.
/// Zero background timers, zero network calls, zero unsolicited permission dialogs (`ADR-006`, `MOT-01..05`).
public final class LiveEventKitCalendarProvider: @unchecked Sendable, CalendarEventProviding {
    private let lock = NSLock()
    private var cachedStore: EKEventStore?

    public init() {}

    public func authorizationState() async -> CalendarAuthorizationState {
        Self.mapStatus(EKEventStore.authorizationStatus(for: .event))
    }

    public func requestAccess() async -> CalendarAuthorizationState {
        let store = ensureStore()
        _ = try? await store.requestFullAccessToEvents()
        return Self.mapStatus(EKEventStore.authorizationStatus(for: .event))
    }

    public func fetchEvents(from startDate: Date, to endDate: Date, includeAllDay: Bool) async -> [CalendarAgendaItem] {
        guard Self.mapStatus(EKEventStore.authorizationStatus(for: .event)) == .authorized else {
            return []
        }
        let store = ensureStore()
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
                return CalendarAgendaItem(
                    id: event.eventIdentifier ?? "\(event.startDate.timeIntervalSince1970)-\(event.title ?? "")",
                    title: (event.title?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 } ?? "Untitled",
                    startDate: event.startDate,
                    endDate: event.endDate,
                    isAllDay: event.isAllDay,
                    calendarTitle: event.calendar?.title ?? "",
                    location: (trimmedLocation?.isEmpty == false) ? trimmedLocation : nil,
                    meetingURLString: meetingURL
                )
            }
    }

    private func ensureStore() -> EKEventStore {
        lock.withLock {
            if let cachedStore { return cachedStore }
            let created = EKEventStore()
            cachedStore = created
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
                (includeAllDay || !item.isAllDay) && item.endDate >= startDate && item.startDate <= endDate
            }
            .sorted { $0.startDate < $1.startDate }
    }
}

private actor CalendarPluginStateActor {
    var includeAllDay: Bool = true
    var lookaheadHours: Int = 24
    var revision: UInt64 = 1
    var lastAuthorizationState: CalendarAuthorizationState = .notDetermined
    var lastEventCount: Int = 0
    var lastNextMeetingURL: String?

    func setIncludeAllDay(_ value: Bool) {
        includeAllDay = value
        revision &+= 1
    }

    func setLookaheadHours(_ value: Int) {
        lookaheadHours = min(72, max(6, value))
        revision &+= 1
    }

    func bumpRevision() -> UInt64 {
        revision &+= 1
        return revision
    }

    func recordRender(
        authState: CalendarAuthorizationState,
        eventCount: Int,
        nextMeetingURL: String?
    ) {
        lastAuthorizationState = authState
        lastEventCount = eventCount
        lastNextMeetingURL = nextMeetingURL
    }

    func config() -> (includeAllDay: Bool, lookaheadHours: Int, revision: UInt64) {
        (includeAllDay, lookaheadHours, revision)
    }

    func diagnostics() -> (auth: CalendarAuthorizationState, count: Int, includeAllDay: Bool, lookaheadHours: Int) {
        (lastAuthorizationState, lastEventCount, includeAllDay, lookaheadHours)
    }

    func currentNextMeetingURL() -> String? {
        lastNextMeetingURL
    }
}

/// 100% local offline Apple `EventKit` Calendar & Countdown built-in plugin for Weave Island 3.0 (`ADR-025` Step 2).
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
            preferredCompartmentWidth: 468,
            preferredCompartmentHeight: 210,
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
                            ),
                            PluginSettingField(
                                id: "calendarPermissionLink",
                                titleKey: "privacy.permission.calendars.title",
                                control: .permissionLink(permission: .calendars),
                                requiresCapability: .calendarRead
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
    private let stateActor = CalendarPluginStateActor()
    private let contextLock = NSLock()
    private var activeContext: PluginContext?

    public init(
        provider: any CalendarEventProviding = LiveEventKitCalendarProvider(),
        hostActions: CalendarPluginHostActions = CalendarPluginHostActions(),
        nowProvider: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.provider = provider
        self.hostActions = hostActions
        self.nowProvider = nowProvider
        self.manifest = PluginManifest(
            id: Self.pluginID,
            displayNameKey: "calendar.plugin.title",
            summaryKey: "calendar.plugin.summary",
            iconName: "calendar",
            author: "Primordial Weave",
            category: .productivity,
            license: "Proprietary",
            version: "1.0.0",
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
        let lookaheadRaw = await context.services?.settings?.value(forKey: "lookaheadHours")?.stringValue ?? "24"
        await stateActor.setIncludeAllDay(includeAllDay)
        await stateActor.setLookaheadHours(Int(lookaheadRaw) ?? 24)
    }

    public func deactivate() async {
        contextLock.withLock {
            activeContext = nil
        }
    }

    public func handleSettingChanged(key: String, value: PluginSettingValue?) async {
        switch key {
        case "includeAllDayEvents":
            await stateActor.setIncludeAllDay(value?.boolValue ?? true)
        case "lookaheadHours":
            if let raw = value?.stringValue, let hours = Int(raw) {
                await stateActor.setLookaheadHours(hours)
            }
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
        let cfg = await stateActor.config()
        let auth = await provider.authorizationState()

        switch auth {
        case .notDetermined:
            await stateActor.recordRender(authState: auth, eventCount: 0, nextMeetingURL: nil)
            return JadeDeclarativeViewSnapshot(
                title: "calendar.widget.title",
                subtitle: nil,
                iconName: "calendar",
                nodes: [
                    .vstack(id: "calendar.auth.prompt", spacing: 8, children: [
                        .text(id: "calendar.auth.title", content: "calendar.permission.prompt", style: .caption),
                        .actionButton(
                            id: "calendar.btn.authorize",
                            title: "calendar.permission.authorize",
                            iconName: "calendar",
                            actionID: "calendar.authorize",
                            emphasis: .primary
                        )
                    ])
                ],
                revision: cfg.revision
            )

        case .denied, .restricted:
            await stateActor.recordRender(authState: auth, eventCount: 0, nextMeetingURL: nil)
            return JadeDeclarativeViewSnapshot(
                title: "calendar.widget.title",
                subtitle: nil,
                iconName: "calendar",
                nodes: [
                    .vstack(id: "calendar.auth.denied", spacing: 8, children: [
                        .badge(id: "calendar.denied.badge", title: "settings.privacy.status.restricted", iconName: "warning", tone: .amber),
                        .actionButton(
                            id: "calendar.btn.openSettings",
                            title: "clipboard.access.openSettings",
                            iconName: "settings",
                            actionID: "calendar.openSettings",
                            emphasis: .soft
                        )
                    ])
                ],
                revision: cfg.revision
            )

        case .authorized:
            let now = nowProvider()
            let windowEnd = now.addingTimeInterval(TimeInterval(cfg.lookaheadHours) * 3600)
            let fetched = await provider.fetchEvents(
                from: now,
                to: windowEnd,
                includeAllDay: cfg.includeAllDay
            )
            // Prioritize timed meetings ahead of all-day banners so a holiday/sprint banner never buries an imminent meeting countdown.
            let upcoming = fetched.sorted { lhs, rhs in
                if lhs.isAllDay != rhs.isAllDay { return !lhs.isAllDay }
                if lhs.startDate != rhs.startDate { return lhs.startDate < rhs.startDate }
                return lhs.endDate < rhs.endDate
            }
            let nextEvent = upcoming.first
            await stateActor.recordRender(
                authState: auth,
                eventCount: upcoming.count,
                nextMeetingURL: nextEvent?.meetingURLString
            )
            let subtitle = upcoming.isEmpty ? nil : "\(upcoming.count)"

            if hostActions.isMistEnabled() {
                var mistChildren: [JadeDeclarativeNode] = [
                    .badge(id: "calendar.mist.badge", title: "island.action.mist", iconName: "mistVeil", tone: .muted)
                ]
                if let nextEvent {
                    let countdown = formatCountdown(for: nextEvent, now: now)
                    mistChildren.append(
                        .badge(id: "calendar.mist.eta", title: countdown.label, iconName: "clock", tone: countdown.tone)
                    )
                }
                return JadeDeclarativeViewSnapshot(
                    title: "calendar.widget.title",
                    subtitle: subtitle,
                    iconName: "calendar",
                    nodes: [
                        .hstack(id: "calendar.mist.row", spacing: 8, children: mistChildren)
                    ],
                    revision: cfg.revision
                )
            }

            guard let nextEvent else {
                var emptyNodes: [JadeDeclarativeNode] = [
                    .emptyState(
                        id: "calendar.empty",
                        iconName: "calendar",
                        title: "calendar.empty.title",
                        subtitle: nil
                    )
                ]
                if isCompartment {
                    emptyNodes.append(
                        .actionButton(
                            id: "calendar.btn.refreshEmpty",
                            title: "calendar.action.refresh",
                            iconName: "refresh",
                            actionID: "calendar.refresh",
                            emphasis: .soft
                        )
                    )
                }
                return JadeDeclarativeViewSnapshot(
                    title: "calendar.widget.title",
                    subtitle: nil,
                    iconName: "calendar",
                    nodes: emptyNodes,
                    revision: cfg.revision
                )
            }

            let countdown = formatCountdown(for: nextEvent, now: now)
            let timeRange = formatTimeRange(for: nextEvent)

            if !isCompartment && size == .small1x1 {
                return JadeDeclarativeViewSnapshot(
                    title: "calendar.widget.title",
                    subtitle: subtitle,
                    iconName: "calendar",
                    nodes: [
                        .vstack(id: "calendar.small", spacing: 5, children: [
                            .badge(id: "calendar.small.badge", title: countdown.label, iconName: "clock", tone: countdown.tone),
                            .text(id: "calendar.small.title", content: nextEvent.title, style: .title),
                            .text(id: "calendar.small.time", content: timeRange, style: .code)
                        ])
                    ],
                    revision: cfg.revision
                )
            }

            if !isCompartment && size == .wide2x1 {
                var wideNodes: [JadeDeclarativeNode] = [
                    .hstack(id: "calendar.wide.hero", spacing: 8, children: [
                        .badge(id: "calendar.wide.badge", title: countdown.label, iconName: "clock", tone: countdown.tone),
                        .text(id: "calendar.wide.title", content: nextEvent.title, style: .title)
                    ])
                ]
                if nextEvent.meetingURLString != nil {
                    wideNodes.append(
                        .hstack(id: "calendar.wide.meta", spacing: 8, children: [
                            .keyValue(id: "calendar.wide.time", label: nextEvent.calendarTitle.isEmpty ? "calendar.widget.title" : nextEvent.calendarTitle, value: timeRange, monospaced: true),
                            .actionButton(
                                id: "calendar.wide.copyLink",
                                title: "calendar.action.copyMeetingLink",
                                iconName: "link",
                                actionID: "calendar.copyMeetingLink",
                                emphasis: .soft
                            )
                        ])
                    )
                } else if upcoming.count > 1 {
                    let second = upcoming[1]
                    wideNodes.append(
                        .keyValue(
                            id: "calendar.wide.second",
                            label: second.title,
                            value: formatTimeRange(for: second),
                            monospaced: true
                        )
                    )
                } else {
                    wideNodes.append(
                        .keyValue(
                            id: "calendar.wide.timeOnly",
                            label: nextEvent.location ?? (nextEvent.calendarTitle.isEmpty ? "calendar.widget.title" : nextEvent.calendarTitle),
                            value: timeRange,
                            monospaced: true
                        )
                    )
                }
                return JadeDeclarativeViewSnapshot(
                    title: "calendar.widget.title",
                    subtitle: subtitle,
                    iconName: "calendar",
                    nodes: wideNodes,
                    revision: cfg.revision
                )
            }

            // Studio 1x2 / 2x2 / Dedicated Top-Wing Compartment
            var nodes: [JadeDeclarativeNode] = [
                .card(
                    id: "calendar.hero.card",
                    title: nextEvent.title,
                    subtitle: timeRange,
                    iconName: "calendar",
                    children: [
                        .hstack(id: "calendar.hero.badges", spacing: 6, children: [
                            .badge(id: "calendar.hero.countdown", title: countdown.label, iconName: "clock", tone: countdown.tone)
                        ] + (nextEvent.location.map { loc in
                            [.text(id: "calendar.hero.loc", content: loc, style: .caption)]
                        } ?? []))
                    ]
                )
            ]

            let restLimit = isCompartment ? 3 : 2
            let rest = Array(upcoming.dropFirst().prefix(restLimit))
            if !rest.isEmpty {
                let rows: [JadeDeclarativeNode] = rest.map { item in
                    .keyValue(
                        id: "calendar.row.\(item.id)",
                        label: item.title,
                        value: formatTimeRange(for: item),
                        monospaced: true
                    )
                }
                nodes.append(.vstack(id: "calendar.upcoming.rows", spacing: 5, children: rows))
            }

            var footer: [JadeDeclarativeNode] = []
            if nextEvent.meetingURLString != nil {
                footer.append(
                    .actionButton(
                        id: "calendar.btn.copyMeeting",
                        title: "calendar.action.copyMeetingLink",
                        iconName: "link",
                        actionID: "calendar.copyMeetingLink",
                        emphasis: .primary
                    )
                )
            }
            footer.append(
                .actionButton(
                    id: "calendar.btn.refresh",
                    title: "calendar.action.refresh",
                    iconName: "refresh",
                    actionID: "calendar.refresh",
                    emphasis: footer.isEmpty ? .primary : .soft
                )
            )
            nodes.append(.hstack(id: "calendar.footer", spacing: 6, children: footer))

            return JadeDeclarativeViewSnapshot(
                title: "calendar.widget.title",
                subtitle: subtitle,
                iconName: "calendar",
                nodes: nodes,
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
        switch event.actionID {
        case "calendar.authorize":
            let nextAuth = await provider.requestAccess()
            _ = await stateActor.bumpRevision()
            if nextAuth == .authorized {
                await context?.services?.feedback?.performHaptic(.confirmation)
            }
            return await renderIslandWidget(
                widgetID: widgetID,
                size: size,
                isCompartment: isCompartment,
                fieldValues: event.fieldValues
            )

        case "calendar.openSettings":
            await context?.services?.permissions?.openSystemSettings(for: .calendars)
            return await renderIslandWidget(
                widgetID: widgetID,
                size: size,
                isCompartment: isCompartment,
                fieldValues: event.fieldValues
            )

        case "calendar.copyMeetingLink":
            if let url = await stateActor.currentNextMeetingURL() {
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

        case "calendar.refresh":
            _ = await stateActor.bumpRevision()
            await context?.services?.feedback?.performHaptic(.alignment)
            return await renderIslandWidget(
                widgetID: widgetID,
                size: size,
                isCompartment: isCompartment,
                fieldValues: event.fieldValues
            )

        default:
            return nil
        }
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
            "lookaheadHours": "\(diag.lookaheadHours)"
        ]
    }

    private func formatTimeRange(for item: CalendarAgendaItem) -> String {
        if item.isAllDay {
            return hostActions.localize("calendar.allDay")
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm"
        return "\(formatter.string(from: item.startDate))–\(formatter.string(from: item.endDate))"
    }

    private func formatCountdown(for item: CalendarAgendaItem, now: Date) -> (label: String, tone: JadeDeclarativeTone) {
        if item.isAllDay {
            return (hostActions.localize("calendar.allDay"), .blue)
        }
        if item.startDate <= now && item.endDate > now {
            return (hostActions.localize("calendar.badge.now"), .emerald)
        }
        let deltaSeconds = max(0, item.startDate.timeIntervalSince(now))
        let minutes = Int(ceil(deltaSeconds / 60.0))
        if minutes < 60 {
            let formatted = String(format: hostActions.localize("calendar.badge.inMinutes"), max(1, minutes))
            return (formatted, minutes <= 15 ? .amber : .jade)
        }
        let hours = Int(round(deltaSeconds / 3600.0))
        if hours < 24 {
            let formatted = String(format: hostActions.localize("calendar.badge.inHours"), max(1, hours))
            return (formatted, .blue)
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "MM-dd HH:mm"
        return (formatter.string(from: item.startDate), .muted)
    }
}
