import Foundation

/// Semantic text style for declarative Liquid Celadon Jade plugin views (`ADR-016`, `ADR-022`).
public enum JadeDeclarativeTextStyle: String, Codable, Sendable, Equatable {
    case title
    case sectionHeader
    case body
    case caption
    case code
}

/// Semantic tone for declarative Jade badges, pills, and toast feedback.
public enum JadeDeclarativeTone: String, Codable, Sendable, Equatable {
    case jade
    case emerald
    case amber
    case blue
    case muted
    case destructive
}

/// Emphasis style for declarative Jade action buttons.
public enum JadeDeclarativeButtonEmphasis: String, Codable, Sendable, Equatable {
    case primary
    case soft
    case subtle
}

/// Adaptive footprint layout for the native Obsidian Gold Calendar deck (`月令`).
public enum JadeCalendarDeckLayout: String, Codable, Sendable, Equatable {
    case compact1x1
    case wide2x1
    case tall1x2
    case canvas2x2
    case compartment
}

/// Authorization and privacy state of the native Obsidian Gold Calendar deck (`月令`).
public enum JadeCalendarDeckStatus: String, Codable, Sendable, Equatable {
    case authorized
    case notDetermined
    case denied
    case mistRedacted
}

/// Single event row rendered inside `JadeObsidianCalendarDeckView` (pure Foundation, `BKD-01`).
public struct JadeCalendarDeckEvent: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let title: String
    public let calendarTitle: String
    public let accentHex: String?
    public let timeLabel: String
    public let endTimeLabel: String?
    public let countdownLabel: String?
    public let location: String?
    public let meetingURL: String?
    public let isAllDay: Bool
    public let isOngoing: Bool
    public let isPast: Bool
    public let progress: Double?
    public let startEpoch: Double?
    public let endEpoch: Double?
    public let dayFraction: Double?

    public init(
        id: String,
        title: String,
        calendarTitle: String = "",
        accentHex: String? = nil,
        timeLabel: String,
        endTimeLabel: String? = nil,
        countdownLabel: String? = nil,
        location: String? = nil,
        meetingURL: String? = nil,
        isAllDay: Bool = false,
        isOngoing: Bool = false,
        isPast: Bool = false,
        progress: Double? = nil,
        startEpoch: Double? = nil,
        endEpoch: Double? = nil,
        dayFraction: Double? = nil
    ) {
        self.id = id
        self.title = title
        self.calendarTitle = calendarTitle
        self.accentHex = accentHex
        self.timeLabel = timeLabel
        self.endTimeLabel = endTimeLabel
        self.countdownLabel = countdownLabel
        self.location = location
        self.meetingURL = meetingURL
        self.isAllDay = isAllDay
        self.isOngoing = isOngoing
        self.isPast = isPast
        self.progress = progress
        self.startEpoch = startEpoch
        self.endEpoch = endEpoch
        self.dayFraction = dayFraction
    }
}

/// Single day cell inside the interactive mini/full month calendar matrix (`月令`).
public struct JadeCalendarDeckDayCell: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let dayNumber: Int
    public let lunarShort: String?
    public let isCurrentMonth: Bool
    public let isToday: Bool
    public let isSelected: Bool
    public let isWeekend: Bool
    public let dotHexes: [String]

    public init(
        id: String,
        dayNumber: Int,
        lunarShort: String? = nil,
        isCurrentMonth: Bool,
        isToday: Bool,
        isSelected: Bool,
        isWeekend: Bool = false,
        dotHexes: [String] = []
    ) {
        self.id = id
        self.dayNumber = dayNumber
        self.lunarShort = lunarShort
        self.isCurrentMonth = isCurrentMonth
        self.isToday = isToday
        self.isSelected = isSelected
        self.isWeekend = isWeekend
        self.dotHexes = dotHexes
    }
}

/// Complete declarative payload for the native Obsidian Gold 月令 calendar widget & compartment.
public struct JadeCalendarDeckModel: Codable, Sendable, Equatable {
    public let layout: JadeCalendarDeckLayout
    public let status: JadeCalendarDeckStatus
    public let title: String
    public let monthTitle: String
    public let lunarSubtitle: String?
    public let todayWeekday: String
    public let todayDayNumber: String
    public let todayMonthShort: String
    public let todayLunarShort: String?
    public let selectedDayTitle: String
    public let selectedDayLunar: String?
    public let weekOfYearLabel: String
    public let weekdaySymbols: [String]
    public let dayCells: [JadeCalendarDeckDayCell]
    public let events: [JadeCalendarDeckEvent]
    public let spotlightEvent: JadeCalendarDeckEvent?
    public let mistCountdownLabel: String?
    public let todayDotHexes: [String]
    public let todayTotalCount: Int
    public let todayRemainingCount: Int
    public let isViewingToday: Bool
    public let isPreviewMode: Bool
    public let authorizeActionID: String
    public let openSettingsActionID: String
    public let refreshActionID: String
    public let prevMonthActionID: String
    public let nextMonthActionID: String
    public let goTodayActionID: String
    public let selectDayActionPrefix: String
    public let joinMeetingActionPrefix: String
    public let copyMeetingLinkActionID: String
    public let copyMeetingLinkPrefix: String
    public let openCalendarAppActionID: String
    public let controlCenterTileSize: ControlCenterTileSize?
    public let snapshotEpoch: Double?

    public init(
        layout: JadeCalendarDeckLayout,
        status: JadeCalendarDeckStatus,
        title: String = "calendar.widget.title",
        monthTitle: String = "",
        lunarSubtitle: String? = nil,
        todayWeekday: String = "",
        todayDayNumber: String = "",
        todayMonthShort: String = "",
        todayLunarShort: String? = nil,
        selectedDayTitle: String = "",
        selectedDayLunar: String? = nil,
        weekOfYearLabel: String = "",
        weekdaySymbols: [String] = [],
        dayCells: [JadeCalendarDeckDayCell] = [],
        events: [JadeCalendarDeckEvent] = [],
        spotlightEvent: JadeCalendarDeckEvent? = nil,
        mistCountdownLabel: String? = nil,
        todayDotHexes: [String] = [],
        todayTotalCount: Int = 0,
        todayRemainingCount: Int = 0,
        isViewingToday: Bool = true,
        isPreviewMode: Bool = false,
        authorizeActionID: String = "calendar.authorize",
        openSettingsActionID: String = "calendar.openSettings",
        refreshActionID: String = "calendar.refresh",
        prevMonthActionID: String = "calendar.prevMonth",
        nextMonthActionID: String = "calendar.nextMonth",
        goTodayActionID: String = "calendar.goToday",
        selectDayActionPrefix: String = "calendar.selectDay.",
        joinMeetingActionPrefix: String = "calendar.joinMeeting.",
        copyMeetingLinkActionID: String = "calendar.copyMeetingLink",
        copyMeetingLinkPrefix: String = "calendar.copyMeetingLink.",
        openCalendarAppActionID: String = "calendar.openCalendarApp",
        controlCenterTileSize: ControlCenterTileSize? = nil,
        snapshotEpoch: Double? = nil
    ) {
        self.layout = layout
        self.status = status
        self.title = title
        self.monthTitle = monthTitle
        self.lunarSubtitle = lunarSubtitle
        self.todayWeekday = todayWeekday
        self.todayDayNumber = todayDayNumber
        self.todayMonthShort = todayMonthShort
        self.todayLunarShort = todayLunarShort
        self.selectedDayTitle = selectedDayTitle
        self.selectedDayLunar = selectedDayLunar
        self.weekOfYearLabel = weekOfYearLabel
        self.weekdaySymbols = weekdaySymbols
        self.dayCells = dayCells
        self.events = events
        self.spotlightEvent = spotlightEvent
        self.mistCountdownLabel = mistCountdownLabel
        self.todayDotHexes = todayDotHexes
        self.todayTotalCount = todayTotalCount
        self.todayRemainingCount = todayRemainingCount
        self.isViewingToday = isViewingToday
        self.isPreviewMode = isPreviewMode
        self.authorizeActionID = authorizeActionID
        self.openSettingsActionID = openSettingsActionID
        self.refreshActionID = refreshActionID
        self.prevMonthActionID = prevMonthActionID
        self.nextMonthActionID = nextMonthActionID
        self.goTodayActionID = goTodayActionID
        self.selectDayActionPrefix = selectDayActionPrefix
        self.joinMeetingActionPrefix = joinMeetingActionPrefix
        self.copyMeetingLinkActionID = copyMeetingLinkActionID
        self.copyMeetingLinkPrefix = copyMeetingLinkPrefix
        self.openCalendarAppActionID = openCalendarAppActionID
        self.controlCenterTileSize = controlCenterTileSize
        self.snapshotEpoch = snapshotEpoch
    }
}

/// Visual layout family rendered by `JadeDeclarativeNode.weatherDeck`.
public enum JadeWeatherDeckLayout: String, Codable, Sendable, Equatable {
    case compact1x1
    case wide2x1
    case tall1x2
    case canvas2x2
    case compartment
}

/// Atmospheric sky & motion condition rendered by `JadeDeclarativeNode.weatherDeck`.
public enum JadeWeatherCondition: String, Codable, Sendable, Equatable, CaseIterable {
    case clearDay
    case clearNight
    case partlyCloudy
    case cloudy
    case fog
    case rain
    case snow
    case thunderstorm
}

/// Operational data status of a `JadeWeatherDeckModel`.
public enum JadeWeatherDeckStatus: String, Codable, Sendable, Equatable {
    case live
    case preview
    case offline
    case error
    case mistRedacted
}

/// Single hourly forecast point rendered inside `2×1`, `2×2`, and `compartment` weather ribbons.
public struct JadeWeatherHourlyPoint: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let timeLabel: String
    public let temperatureLabel: String
    public let condition: JadeWeatherCondition
    public let precipChance: Int?

    public init(
        id: String,
        timeLabel: String,
        temperatureLabel: String,
        condition: JadeWeatherCondition,
        precipChance: Int? = nil
    ) {
        self.id = id
        self.timeLabel = timeLabel
        self.temperatureLabel = temperatureLabel
        self.condition = condition
        self.precipChance = precipChance
    }
}

/// Single daily forecast row rendered with a proportional thermal range bar (`1×2` & `compartment`).
public struct JadeWeatherDailyPoint: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let dayLabel: String
    public let condition: JadeWeatherCondition
    public let lowLabel: String
    public let highLabel: String
    public let lowFraction: Double
    public let highFraction: Double
    public let precipChance: Int?

    public init(
        id: String,
        dayLabel: String,
        condition: JadeWeatherCondition,
        lowLabel: String,
        highLabel: String,
        lowFraction: Double,
        highFraction: Double,
        precipChance: Int? = nil
    ) {
        self.id = id
        self.dayLabel = dayLabel
        self.condition = condition
        self.lowLabel = lowLabel
        self.highLabel = highLabel
        self.lowFraction = lowFraction
        self.highFraction = highFraction
        self.precipChance = precipChance
    }
}

/// Compact atmospheric telemetry item (wind, humidity, UV, AQI, pressure, etc.).
public struct JadeWeatherMetricItem: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let label: String
    public let value: String
    public let detail: String?
    public let tone: JadeDeclarativeTone

    public init(
        id: String,
        label: String,
        value: String,
        detail: String? = nil,
        tone: JadeDeclarativeTone = .jade
    ) {
        self.id = id
        self.label = label
        self.value = value
        self.detail = detail
        self.tone = tone
    }

    private enum CodingKeys: String, CodingKey {
        case id, label, value, detail, tone
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        label = try c.decode(String.self, forKey: .label)
        value = try c.decode(String.self, forKey: .value)
        detail = try c.decodeIfPresent(String.self, forKey: .detail)
        tone = try c.decodeIfPresent(JadeDeclarativeTone.self, forKey: .tone) ?? .jade
    }
}

/// Switchable city pill shown in `compartment` / Hub atmospheric headers.
public struct JadeWeatherCityChip: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let name: String
    public let isSelected: Bool
    public let actionID: String
    public let isLocated: Bool

    public init(
        id: String,
        name: String,
        isSelected: Bool,
        actionID: String,
        isLocated: Bool = false
    ) {
        self.id = id
        self.name = name
        self.isSelected = isSelected
        self.actionID = actionID
        self.isLocated = isLocated
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, isSelected, actionID, isLocated
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        isSelected = try c.decode(Bool.self, forKey: .isSelected)
        actionID = try c.decode(String.self, forKey: .actionID)
        isLocated = try c.decodeIfPresent(Bool.self, forKey: .isLocated) ?? false
    }
}

/// Lightweight autocomplete suggestion entry for declarative weather city search.
public struct JadeWeatherCitySuggestion: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let name: String
    public let subtitle: String?
    public let query: String
    public let aliases: [String]
    public let isAdded: Bool

    public init(
        id: String,
        name: String,
        subtitle: String? = nil,
        query: String,
        aliases: [String] = [],
        isAdded: Bool = false
    ) {
        self.id = id
        self.name = name
        self.subtitle = subtitle
        self.query = query
        self.aliases = aliases
        self.isAdded = isAdded
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, subtitle, query, aliases, isAdded
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        subtitle = try c.decodeIfPresent(String.self, forKey: .subtitle)
        query = try c.decodeIfPresent(String.self, forKey: .query) ?? name
        aliases = try c.decodeIfPresent([String].self, forKey: .aliases) ?? []
        isAdded = try c.decodeIfPresent(Bool.self, forKey: .isAdded) ?? false
    }
}

/// Complete declarative weather observatory payload rendered natively by `JadeObsidianWeatherDeckView`.
/// Keeps `WeavePluginKit` 100% Foundation-only while enabling GPU-composited atmospheric animations
/// across all Island widget footprints (`1×1`, `2×1`, `1×2`, `2×2`), dedicated compartments, Hub pages,
/// and pinned standalone menu-bar popovers.
public struct JadeWeatherDeckModel: Codable, Sendable, Equatable {
    public let layout: JadeWeatherDeckLayout
    public let status: JadeWeatherDeckStatus
    public let locationName: String
    public let regionSubtitle: String?
    public let condition: JadeWeatherCondition
    public let conditionLabel: String
    public let temperatureLabel: String
    public let feelsLikeLabel: String?
    public let highLowLabel: String?
    public let statusBadge: String?
    public let updatedLabel: String?
    public let solarProgress: Double?
    public let sunriseLabel: String?
    public let sunsetLabel: String?
    public let hourly: [JadeWeatherHourlyPoint]
    public let daily: [JadeWeatherDailyPoint]
    public let metrics: [JadeWeatherMetricItem]
    public let cities: [JadeWeatherCityChip]
    public let refreshActionID: String?
    public let nextCityActionID: String?
    public let cycleSceneActionID: String?
    public let toggleUnitActionID: String?
    public let locateActionID: String?
    public let addCityActionID: String?
    public let addCityFieldID: String?
    public let addCityPlaceholder: String?
    public let removeCityActionID: String?
    public let citySuggestions: [JadeWeatherCitySuggestion]
    public let showsCardFrame: Bool

    public init(
        layout: JadeWeatherDeckLayout = .canvas2x2,
        status: JadeWeatherDeckStatus = .preview,
        locationName: String,
        regionSubtitle: String? = nil,
        condition: JadeWeatherCondition = .clearDay,
        conditionLabel: String,
        temperatureLabel: String,
        feelsLikeLabel: String? = nil,
        highLowLabel: String? = nil,
        statusBadge: String? = nil,
        updatedLabel: String? = nil,
        solarProgress: Double? = nil,
        sunriseLabel: String? = nil,
        sunsetLabel: String? = nil,
        hourly: [JadeWeatherHourlyPoint] = [],
        daily: [JadeWeatherDailyPoint] = [],
        metrics: [JadeWeatherMetricItem] = [],
        cities: [JadeWeatherCityChip] = [],
        refreshActionID: String? = nil,
        nextCityActionID: String? = nil,
        cycleSceneActionID: String? = nil,
        toggleUnitActionID: String? = nil,
        locateActionID: String? = nil,
        addCityActionID: String? = nil,
        addCityFieldID: String? = nil,
        addCityPlaceholder: String? = nil,
        removeCityActionID: String? = nil,
        citySuggestions: [JadeWeatherCitySuggestion] = [],
        showsCardFrame: Bool = false
    ) {
        self.layout = layout
        self.status = status
        self.locationName = locationName
        self.regionSubtitle = regionSubtitle
        self.condition = condition
        self.conditionLabel = conditionLabel
        self.temperatureLabel = temperatureLabel
        self.feelsLikeLabel = feelsLikeLabel
        self.highLowLabel = highLowLabel
        self.statusBadge = statusBadge
        self.updatedLabel = updatedLabel
        self.solarProgress = solarProgress
        self.sunriseLabel = sunriseLabel
        self.sunsetLabel = sunsetLabel
        self.hourly = hourly
        self.daily = daily
        self.metrics = metrics
        self.cities = cities
        self.refreshActionID = refreshActionID
        self.nextCityActionID = nextCityActionID
        self.cycleSceneActionID = cycleSceneActionID
        self.toggleUnitActionID = toggleUnitActionID
        self.locateActionID = locateActionID
        self.addCityActionID = addCityActionID
        self.addCityFieldID = addCityFieldID
        self.addCityPlaceholder = addCityPlaceholder
        self.removeCityActionID = removeCityActionID
        self.citySuggestions = citySuggestions
        self.showsCardFrame = showsCardFrame
    }

    private enum CodingKeys: String, CodingKey {
        case layout, status, locationName, regionSubtitle, condition, conditionLabel
        case temperatureLabel, feelsLikeLabel, highLowLabel, statusBadge, updatedLabel
        case solarProgress, sunriseLabel, sunsetLabel
        case hourly, daily, metrics, cities
        case refreshActionID, nextCityActionID, cycleSceneActionID, toggleUnitActionID, locateActionID
        case addCityActionID, addCityFieldID, addCityPlaceholder, removeCityActionID, citySuggestions
        case showsCardFrame
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        layout = try c.decodeIfPresent(JadeWeatherDeckLayout.self, forKey: .layout) ?? .canvas2x2
        status = try c.decodeIfPresent(JadeWeatherDeckStatus.self, forKey: .status) ?? .preview
        locationName = try c.decode(String.self, forKey: .locationName)
        regionSubtitle = try c.decodeIfPresent(String.self, forKey: .regionSubtitle)
        condition = try c.decodeIfPresent(JadeWeatherCondition.self, forKey: .condition) ?? .clearDay
        conditionLabel = try c.decode(String.self, forKey: .conditionLabel)
        temperatureLabel = try c.decode(String.self, forKey: .temperatureLabel)
        feelsLikeLabel = try c.decodeIfPresent(String.self, forKey: .feelsLikeLabel)
        highLowLabel = try c.decodeIfPresent(String.self, forKey: .highLowLabel)
        statusBadge = try c.decodeIfPresent(String.self, forKey: .statusBadge)
        updatedLabel = try c.decodeIfPresent(String.self, forKey: .updatedLabel)
        solarProgress = try c.decodeIfPresent(Double.self, forKey: .solarProgress)
        sunriseLabel = try c.decodeIfPresent(String.self, forKey: .sunriseLabel)
        sunsetLabel = try c.decodeIfPresent(String.self, forKey: .sunsetLabel)
        hourly = try c.decodeIfPresent([JadeWeatherHourlyPoint].self, forKey: .hourly) ?? []
        daily = try c.decodeIfPresent([JadeWeatherDailyPoint].self, forKey: .daily) ?? []
        metrics = try c.decodeIfPresent([JadeWeatherMetricItem].self, forKey: .metrics) ?? []
        cities = try c.decodeIfPresent([JadeWeatherCityChip].self, forKey: .cities) ?? []
        refreshActionID = try c.decodeIfPresent(String.self, forKey: .refreshActionID)
        nextCityActionID = try c.decodeIfPresent(String.self, forKey: .nextCityActionID)
        cycleSceneActionID = try c.decodeIfPresent(String.self, forKey: .cycleSceneActionID)
        toggleUnitActionID = try c.decodeIfPresent(String.self, forKey: .toggleUnitActionID)
        locateActionID = try c.decodeIfPresent(String.self, forKey: .locateActionID)
        addCityActionID = try c.decodeIfPresent(String.self, forKey: .addCityActionID)
        addCityFieldID = try c.decodeIfPresent(String.self, forKey: .addCityFieldID)
        addCityPlaceholder = try c.decodeIfPresent(String.self, forKey: .addCityPlaceholder)
        removeCityActionID = try c.decodeIfPresent(String.self, forKey: .removeCityActionID)
        citySuggestions = try c.decodeIfPresent([JadeWeatherCitySuggestion].self, forKey: .citySuggestions) ?? []
        showsCardFrame = try c.decodeIfPresent(Bool.self, forKey: .showsCardFrame) ?? false
    }
}

// MARK: - Flow Quick-Run Deck (`织流`)

/// Spatial footprint layout for the native Obsidian Gold Flow quick-run deck (`织流`).
public enum JadeFlowDeckLayout: String, Codable, Sendable, Equatable {
    case compact1x1
    case wide2x1
    case tall1x2
    case canvas2x2
    case compartment
}

/// Availability and privacy status for `JadeFlowDeckModel`.
public enum JadeFlowDeckStatus: String, Codable, Sendable, Equatable {
    case active
    case empty
    case mistRedacted
}

/// Last known execution status for a workflow row or summary pill inside `JadeFlowDeckModel`.
public enum JadeFlowRunState: String, Codable, Sendable, Equatable {
    case running
    case succeeded
    case failed
    case cancelled
}

/// Single workflow launcher card payload rendered inside `JadeObsidianFlowDeckView` (pure Foundation, `BKD-01`).
public struct JadeFlowDeckItem: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let name: String
    public let iconName: String
    public let stepCount: Int
    public let stepIconNames: [String]
    public let isPinned: Bool
    public let isPinnedToIslandDrop: Bool
    public let lastRunState: JadeFlowRunState?
    public let lastRunDurationLabel: String?
    public let actionID: String

    public init(
        id: String,
        name: String,
        iconName: String = "flow",
        stepCount: Int = 0,
        stepIconNames: [String] = [],
        isPinned: Bool = false,
        isPinnedToIslandDrop: Bool = false,
        lastRunState: JadeFlowRunState? = nil,
        lastRunDurationLabel: String? = nil,
        actionID: String
    ) {
        self.id = id
        self.name = name
        self.iconName = iconName
        self.stepCount = max(0, stepCount)
        self.stepIconNames = stepIconNames
        self.isPinned = isPinned
        self.isPinnedToIslandDrop = isPinnedToIslandDrop
        self.lastRunState = lastRunState
        self.lastRunDurationLabel = lastRunDurationLabel
        self.actionID = actionID
    }
}

/// Compact summary of the most recent workflow execution across `WorkflowOrchestrator`.
public struct JadeFlowDeckLastRun: Codable, Sendable, Equatable {
    public let workflowName: String
    public let state: JadeFlowRunState
    public let durationLabel: String?

    public init(
        workflowName: String,
        state: JadeFlowRunState,
        durationLabel: String? = nil
    ) {
        self.workflowName = workflowName
        self.state = state
        self.durationLabel = durationLabel
    }
}

/// Complete declarative payload rendered natively by `JadeObsidianFlowDeckView` (`织流`).
public struct JadeFlowDeckModel: Codable, Sendable, Equatable {
    public let layout: JadeFlowDeckLayout
    public let status: JadeFlowDeckStatus
    public let title: String
    public let items: [JadeFlowDeckItem]
    public let totalCount: Int
    public let runningWorkflowName: String?
    public let lastRunSummary: JadeFlowDeckLastRun?
    public let openStudioActionID: String
    public let isPreviewMode: Bool
    /// Optional active-run telemetry for horological State 02 Shuttle Transit deformation (backward-compatible).
    public let activeWorkflowID: String?
    public let activeStepIndex: Int?
    public let activeStepTotal: Int?
    public let activeStepIcons: [String]?
    public let cancelRunActionID: String?
    /// Explicit Control Center tile footprint (`.card2x2` / `.wide4x2`) when rendered inside ADR-039 Control Center.
    public let controlCenterTileSize: ControlCenterTileSize?

    public init(
        layout: JadeFlowDeckLayout = .wide2x1,
        status: JadeFlowDeckStatus = .active,
        title: String = "island.widget.flowQuickRuns.title",
        items: [JadeFlowDeckItem] = [],
        totalCount: Int = 0,
        runningWorkflowName: String? = nil,
        lastRunSummary: JadeFlowDeckLastRun? = nil,
        openStudioActionID: String = "openStudio",
        isPreviewMode: Bool = false,
        activeWorkflowID: String? = nil,
        activeStepIndex: Int? = nil,
        activeStepTotal: Int? = nil,
        activeStepIcons: [String]? = nil,
        cancelRunActionID: String? = nil,
        controlCenterTileSize: ControlCenterTileSize? = nil
    ) {
        self.layout = layout
        self.status = status
        self.title = title
        self.items = items
        self.totalCount = max(totalCount, items.count)
        self.runningWorkflowName = runningWorkflowName
        self.lastRunSummary = lastRunSummary
        self.openStudioActionID = openStudioActionID
        self.isPreviewMode = isPreviewMode
        self.activeWorkflowID = activeWorkflowID
        self.activeStepIndex = activeStepIndex
        self.activeStepTotal = activeStepTotal
        self.activeStepIcons = activeStepIcons
        self.cancelRunActionID = cancelRunActionID
        self.controlCenterTileSize = controlCenterTileSize
    }
}

/// Layout density for the native horological **译枢 (Yishu / Translate)** deck.
public enum JadeTranslateDeckLayout: String, Codable, Sendable, Equatable {
    case compact1x1
    case wide2x1
    case tall1x2
    case canvas2x2
    case compartment
}

/// Visual operational state of the native horological **译枢** deck.
public enum JadeTranslateDeckStatus: String, Codable, Sendable, Equatable {
    case ready
    case translated
    case missingLanguagePack
    case error
    case mistRedacted
}

/// One selectable translation engine medallion rendered inside `JadeObsidianTranslateDeckView`.
public struct JadeTranslateDeckEngineOption: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let titleKey: String
    public let iconName: String
    public let actionID: String
    public let isSelected: Bool

    public init(
        id: String,
        titleKey: String,
        iconName: String,
        actionID: String,
        isSelected: Bool = false
    ) {
        self.id = id
        self.titleKey = titleKey
        self.iconName = iconName
        self.actionID = actionID
        self.isSelected = isSelected
    }
}

/// Complete declarative payload rendered natively by `JadeObsidianTranslateDeckView` (`译枢`).
public struct JadeTranslateDeckModel: Codable, Sendable, Equatable {
    public let layout: JadeTranslateDeckLayout
    public let status: JadeTranslateDeckStatus
    public let title: String
    public let draftText: String
    public let sourceText: String
    public let translatedText: String
    public let formattedOutput: String
    public let sourceShortCode: String?
    public let targetShortCode: String
    public let pairDisplayLabel: String?
    public let isBilingual: Bool
    public let activeEngineID: String
    public let activeEngineTitleKey: String
    public let activeEngineIconName: String
    public let engineOptions: [JadeTranslateDeckEngineOption]
    public let statusMessageKey: String?
    public let translatedCount: Int
    public let isPreviewMode: Bool
    public let submitDraftActionID: String
    public let translateInputActionID: String
    public let translateClipboardActionID: String
    public let cycleTargetActionID: String
    public let swapLanguagesActionID: String
    public let cycleEngineActionID: String
    public let toggleBilingualActionID: String
    public let copyResultActionID: String
    public let saveToDeskActionID: String
    public let pinToScreenActionID: String
    public let clearActionID: String
    public let openLanguageSettingsActionID: String
    public let controlCenterTileSize: ControlCenterTileSize?

    public init(
        layout: JadeTranslateDeckLayout = .wide2x1,
        status: JadeTranslateDeckStatus = .ready,
        title: String = "plugin.translate.widget.title",
        draftText: String = "",
        sourceText: String = "",
        translatedText: String = "",
        formattedOutput: String = "",
        sourceShortCode: String? = nil,
        targetShortCode: String = "Auto",
        pairDisplayLabel: String? = nil,
        isBilingual: Bool = false,
        activeEngineID: String = "appleOffline",
        activeEngineTitleKey: String = "settings.translate.engine.appleOffline",
        activeEngineIconName: String = "engineAppleLocal",
        engineOptions: [JadeTranslateDeckEngineOption] = [],
        statusMessageKey: String? = nil,
        translatedCount: Int = 0,
        isPreviewMode: Bool = false,
        submitDraftActionID: String = "submit:draft",
        translateInputActionID: String = "translate.input",
        translateClipboardActionID: String = "translate.clipboard",
        cycleTargetActionID: String = "translate.cycleTarget",
        swapLanguagesActionID: String = "translate.swap",
        cycleEngineActionID: String = "translate.cycleEngine",
        toggleBilingualActionID: String = "translate.toggleBilingual",
        copyResultActionID: String = "translate.copy",
        saveToDeskActionID: String = "translate.saveToDesk",
        pinToScreenActionID: String = "translate.pin",
        clearActionID: String = "translate.clear",
        openLanguageSettingsActionID: String = "translate.openLanguageSettings",
        controlCenterTileSize: ControlCenterTileSize? = nil
    ) {
        self.layout = layout
        self.status = status
        self.title = title
        self.draftText = draftText
        self.sourceText = sourceText
        self.translatedText = translatedText
        self.formattedOutput = formattedOutput
        self.sourceShortCode = sourceShortCode
        self.targetShortCode = targetShortCode
        self.pairDisplayLabel = pairDisplayLabel
        self.isBilingual = isBilingual
        self.activeEngineID = activeEngineID
        self.activeEngineTitleKey = activeEngineTitleKey
        self.activeEngineIconName = activeEngineIconName
        self.engineOptions = engineOptions
        self.statusMessageKey = statusMessageKey
        self.translatedCount = max(0, translatedCount)
        self.isPreviewMode = isPreviewMode
        self.submitDraftActionID = submitDraftActionID
        self.translateInputActionID = translateInputActionID
        self.translateClipboardActionID = translateClipboardActionID
        self.cycleTargetActionID = cycleTargetActionID
        self.swapLanguagesActionID = swapLanguagesActionID
        self.cycleEngineActionID = cycleEngineActionID
        self.toggleBilingualActionID = toggleBilingualActionID
        self.copyResultActionID = copyResultActionID
        self.saveToDeskActionID = saveToDeskActionID
        self.pinToScreenActionID = pinToScreenActionID
        self.clearActionID = clearActionID
        self.openLanguageSettingsActionID = openLanguageSettingsActionID
        self.controlCenterTileSize = controlCenterTileSize
    }
}

/// Declarative Liquid Celadon Jade UI tree node rendered natively by the host (`ADR-016`, `ADR-022`).
/// Guarantees visual consistency, WCAG contrast, bilingual support, Reduce Motion, and Reduce Transparency
/// across both native Swift plugins and sandboxed `JavaScriptCore` / `ExtensionKit` extensions.
public indirect enum JadeDeclarativeNode: Codable, Sendable, Equatable, Identifiable {
    case vstack(id: String, spacing: Double = 10, children: [JadeDeclarativeNode])
    case hstack(id: String, spacing: Double = 8, children: [JadeDeclarativeNode])
    case section(id: String, title: String, children: [JadeDeclarativeNode])
    case card(id: String, title: String?, subtitle: String?, iconName: String?, children: [JadeDeclarativeNode])
    case text(id: String, content: String, style: JadeDeclarativeTextStyle = .body)
    case keyValue(id: String, label: String, value: String, monospaced: Bool = false)
    case badge(id: String, title: String, iconName: String? = nil, tone: JadeDeclarativeTone = .jade)
    case progress(id: String, label: String?, fraction: Double)
    case actionButton(
        id: String,
        title: String,
        iconName: String? = nil,
        actionID: String,
        emphasis: JadeDeclarativeButtonEmphasis = .soft
    )
    case textInput(
        id: String,
        fieldID: String,
        label: String?,
        placeholder: String,
        value: String,
        monospaced: Bool = false
    )
    case toggleInput(id: String, fieldID: String, title: String, isOn: Bool)
    case divider(id: String)
    case emptyState(id: String, iconName: String?, title: String, subtitle: String?)
    /// High-glanceability focal metric (Apple WidgetKit style) for chromeless Island tiles.
    case metric(
        id: String,
        value: String,
        label: String? = nil,
        detail: String? = nil,
        iconName: String? = nil,
        tone: JadeDeclarativeTone = .jade
    )
    /// Compact fixed-column grid (`1...4` columns) for multi-metric or multi-action widgets.
    case grid(id: String, columns: Int = 2, spacing: Double = 6, children: [JadeDeclarativeNode])
    /// Flexible layout spacer for edge/corner anchoring inside `vstack` / `hstack`.
    case spacer(id: String)
    /// Rich native audio & music widget deck with artwork/vinyl, waveform scrubbing, and synced lyrics.
    case mediaDeck(id: String, model: JadeMediaDeckModel)
    /// Rich native Obsidian Gold scratchpad & checklist widget deck (`玉笺`).
    case noteDeck(id: String, model: JadeNoteDeckModel)
    /// Rich native Obsidian Gold menu-bar icon manager deck (`敛星`, ADR-033).
    case menuBarDeck(id: String, model: JadeMenuBarDeckModel)
    /// Rich native Obsidian Gold calendar & almanac deck (`月令`).
    case calendarDeck(id: String, model: JadeCalendarDeckModel)
    /// Rich native Obsidian Gold atmospheric weather observatory deck (`万象` & third-party climate plugins).
    case weatherDeck(id: String, model: JadeWeatherDeckModel)
    /// Rich native Obsidian Gold Live Activities & system pulse deck (`知微`, ADR-034).
    case livePulseDeck(id: String, model: JadeLivePulseDeckModel)
    /// Rich native Obsidian Gold serial workflow launcher deck (`织流`).
    case flowDeck(id: String, model: JadeFlowDeckModel)
    /// Rich native Obsidian Gold × Song Celadon multi-engine translation instrument deck (`译枢`).
    case translateDeck(id: String, model: JadeTranslateDeckModel)

    public var id: String {
        switch self {
        case .vstack(let id, _, _),
             .hstack(let id, _, _),
             .section(let id, _, _),
             .card(let id, _, _, _, _),
             .text(let id, _, _),
             .keyValue(let id, _, _, _),
             .badge(let id, _, _, _),
             .progress(let id, _, _),
             .actionButton(let id, _, _, _, _),
             .textInput(let id, _, _, _, _, _),
             .toggleInput(let id, _, _, _),
             .divider(let id),
             .emptyState(let id, _, _, _),
             .metric(let id, _, _, _, _, _),
             .grid(let id, _, _, _),
             .spacer(let id),
             .mediaDeck(let id, _),
             .noteDeck(let id, _),
             .menuBarDeck(let id, _),
             .calendarDeck(let id, _),
             .weatherDeck(let id, _),
             .livePulseDeck(let id, _),
             .flowDeck(let id, _),
             .translateDeck(let id, _):
            return id
        }
    }
}

/// Complete declarative view snapshot returned by a plugin for a Hub page, Toolbox workbench, or Island panel.
public struct JadeDeclarativeViewSnapshot: Codable, Sendable, Equatable {
    public let title: String
    public let subtitle: String?
    public let iconName: String
    public let nodes: [JadeDeclarativeNode]
    public let revision: UInt64
    /// Optional follow-up action ID that the host dispatches asynchronously after
    /// presenting this snapshot so interactive switches stay instantaneous while
    /// live network or heavy refreshes complete in the background.
    public let deferredActionID: String?

    public init(
        title: String,
        subtitle: String? = nil,
        iconName: String = "plugins",
        nodes: [JadeDeclarativeNode],
        revision: UInt64 = 1,
        deferredActionID: String? = nil
    ) {
        self.title = title
        self.subtitle = subtitle
        self.iconName = iconName
        self.nodes = nodes
        self.revision = revision
        self.deferredActionID = deferredActionID
    }

    private enum CodingKeys: String, CodingKey {
        case title, subtitle, iconName, nodes, revision, deferredActionID
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        title = try c.decode(String.self, forKey: .title)
        subtitle = try c.decodeIfPresent(String.self, forKey: .subtitle)
        iconName = try c.decodeIfPresent(String.self, forKey: .iconName) ?? "plugins"
        nodes = try c.decodeIfPresent([JadeDeclarativeNode].self, forKey: .nodes) ?? []
        revision = try c.decodeIfPresent(UInt64.self, forKey: .revision) ?? 1
        deferredActionID = try c.decodeIfPresent(String.self, forKey: .deferredActionID)
    }
}

/// User interaction payload dispatched from host declarative Jade controls back to the owning plugin.
public struct JadeDeclarativeActionEvent: Codable, Sendable, Equatable {
    public let pluginID: String
    public let surfaceID: String
    public let actionID: String
    public let fieldValues: [String: PluginSettingValue]

    public init(
        pluginID: String,
        surfaceID: String,
        actionID: String,
        fieldValues: [String: PluginSettingValue] = [:]
    ) {
        self.pluginID = pluginID
        self.surfaceID = surfaceID
        self.actionID = actionID
        self.fieldValues = fieldValues
    }
}
