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

/// Spatial footprint for declarative media deck widgets (`ADR-025`).
public enum JadeMediaDeckLayout: String, Codable, Sendable, Equatable {
    case compact1x1
    case wide2x1
    case tall1x2
    case canvas2x2
    case compartment
}

/// Playback and availability status rendered by `JadeDeclarativeNode.mediaDeck`.
public enum JadeMediaPlaybackStatus: String, Codable, Sendable, Equatable {
    case playing
    case paused
    case idle
    case permissionNeeded
    case mistRedacted
}

/// Playback order / repeat mode cycled by `JadeDeclarativeNode.mediaDeck` (`2×2` & compartment).
public enum JadeMediaPlaybackMode: String, Codable, Sendable, Equatable, CaseIterable {
    case shuffle
    case sequential
    case repeatAll
    case repeatOne

    public var next: JadeMediaPlaybackMode {
        switch self {
        case .shuffle: return .sequential
        case .sequential: return .repeatAll
        case .repeatAll: return .repeatOne
        case .repeatOne: return .shuffle
        }
    }

    public var iconName: String {
        switch self {
        case .shuffle: return "playShuffle"
        case .sequential: return "playSequential"
        case .repeatAll: return "repeatAll"
        case .repeatOne: return "repeatOne"
        }
    }

    public var titleKey: String {
        switch self {
        case .shuffle: return "media.mode.shuffle"
        case .sequential: return "media.mode.sequential"
        case .repeatAll: return "media.mode.repeatAll"
        case .repeatOne: return "media.mode.repeatOne"
        }
    }
}

/// Timestamped or unsynced lyric entry carried in a declarative media deck snapshot.
public struct JadeMediaDeckLyricEntry: Codable, Sendable, Equatable {
    public let time: Double?
    public let text: String

    public init(time: Double? = nil, text: String) {
        self.time = time
        self.text = text
    }
}

/// Rich, pure-Foundation declarative payload for Obsidian Gold / Liquid Jade audio & music widgets.
/// Keeps `WeavePluginKit` 100% UI-free (`BKD-01`) while allowing any native or external audio plugin
/// to render artwork/vinyl, ambient cover aura, waveform scrubbing, and synced lyrics across all Bento sizes.
public struct JadeMediaDeckModel: Codable, Sendable, Equatable {
    public let layout: JadeMediaDeckLayout
    public let status: JadeMediaPlaybackStatus
    public let title: String
    public let subtitle: String?
    public let album: String?
    public let sourceName: String?
    public let sourceIconName: String
    public let artworkBase64: String?
    public let artworkAppPath: String?
    public let ambientHex: String?
    public let isAppIconFallback: Bool
    public let duration: Double?
    public let position: Double?
    public let positionCapturedAtEpoch: Double?
    public let supportsSeek: Bool
    public let supportsTransport: Bool
    public let lyrics: [JadeMediaDeckLyricEntry]
    public let previousLyric: String?
    public let currentLyric: String?
    public let nextLyric: String?
    public let showsLyricsMode: Bool
    public let waveformSeeds: [Double]
    public let previousActionID: String
    public let previousActionTitle: String
    public let previousActionIconName: String
    public let playPauseActionID: String
    public let playPauseActionTitle: String
    public let playPauseActionIconName: String
    public let nextActionID: String
    public let nextActionTitle: String
    public let nextActionIconName: String
    public let seekActionID: String
    public let toggleLyricsActionID: String
    public let openAppActionID: String
    public let refreshActionID: String
    public let openSettingsActionID: String
    public let playbackMode: JadeMediaPlaybackMode
    public let cyclePlaybackModeActionID: String

    public init(
        layout: JadeMediaDeckLayout,
        status: JadeMediaPlaybackStatus,
        title: String,
        subtitle: String? = nil,
        album: String? = nil,
        sourceName: String? = nil,
        sourceIconName: String = "music",
        artworkBase64: String? = nil,
        artworkAppPath: String? = nil,
        ambientHex: String? = nil,
        isAppIconFallback: Bool = false,
        duration: Double? = nil,
        position: Double? = nil,
        positionCapturedAtEpoch: Double? = nil,
        supportsSeek: Bool = false,
        supportsTransport: Bool = true,
        lyrics: [JadeMediaDeckLyricEntry] = [],
        previousLyric: String? = nil,
        currentLyric: String? = nil,
        nextLyric: String? = nil,
        showsLyricsMode: Bool = false,
        waveformSeeds: [Double] = [],
        previousActionID: String = "media.previous",
        previousActionTitle: String = "media.action.previous",
        previousActionIconName: String = "skipPrevious",
        playPauseActionID: String = "media.playPause",
        playPauseActionTitle: String = "media.action.play",
        playPauseActionIconName: String = "play",
        nextActionID: String = "media.next",
        nextActionTitle: String = "media.action.next",
        nextActionIconName: String = "skipNext",
        seekActionID: String = "media.seek",
        toggleLyricsActionID: String = "media.toggleLyrics",
        openAppActionID: String = "media.openPlayer",
        refreshActionID: String = "media.refresh",
        openSettingsActionID: String = "media.openSettings",
        playbackMode: JadeMediaPlaybackMode = .shuffle,
        cyclePlaybackModeActionID: String = "media.cyclePlaybackMode"
    ) {
        self.layout = layout
        self.status = status
        self.title = title
        self.subtitle = subtitle
        self.album = album
        self.sourceName = sourceName
        self.sourceIconName = sourceIconName
        self.artworkBase64 = artworkBase64
        self.artworkAppPath = artworkAppPath
        self.ambientHex = ambientHex
        self.isAppIconFallback = isAppIconFallback
        self.duration = duration
        self.position = position
        self.positionCapturedAtEpoch = positionCapturedAtEpoch
        self.supportsSeek = supportsSeek
        self.supportsTransport = supportsTransport
        self.lyrics = lyrics
        self.previousLyric = previousLyric
        self.currentLyric = currentLyric
        self.nextLyric = nextLyric
        self.showsLyricsMode = showsLyricsMode
        self.waveformSeeds = waveformSeeds
        self.previousActionID = previousActionID
        self.previousActionTitle = previousActionTitle
        self.previousActionIconName = previousActionIconName
        self.playPauseActionID = playPauseActionID
        self.playPauseActionTitle = playPauseActionTitle
        self.playPauseActionIconName = playPauseActionIconName
        self.nextActionID = nextActionID
        self.nextActionTitle = nextActionTitle
        self.nextActionIconName = nextActionIconName
        self.seekActionID = seekActionID
        self.toggleLyricsActionID = toggleLyricsActionID
        self.openAppActionID = openAppActionID
        self.refreshActionID = refreshActionID
        self.openSettingsActionID = openSettingsActionID
        self.playbackMode = playbackMode
        self.cyclePlaybackModeActionID = cyclePlaybackModeActionID
    }
}

/// Spatial footprint for declarative quick-note deck widgets (`玉笺`).
public enum JadeNoteDeckLayout: String, Codable, Sendable, Equatable {
    case compact1x1
    case wide2x1
    case tall1x2
    case canvas2x2
    case compartment
}

/// Availability and privacy status rendered by `JadeDeclarativeNode.noteDeck`.
public enum JadeNoteDeckStatus: String, Codable, Sendable, Equatable {
    case active
    case empty
    case mistRedacted
}

/// One note / checklist entry inside a declarative `JadeNoteDeckModel`.
public struct JadeNoteDeckItem: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let text: String
    public let tags: [String]
    public let isDone: Bool
    public let isPinned: Bool
    public let relativeTime: String?

    public init(
        id: String,
        text: String,
        tags: [String] = [],
        isDone: Bool = false,
        isPinned: Bool = false,
        relativeTime: String? = nil
    ) {
        self.id = id
        self.text = text
        self.tags = tags
        self.isDone = isDone
        self.isPinned = isPinned
        self.relativeTime = relativeTime
    }
}

/// Rich, pure-Foundation declarative payload for Obsidian Gold / Liquid Jade quick-note widgets (`玉笺`).
/// Keeps `WeavePluginKit` 100% UI-free (`BKD-01`) while enabling tactile checklist rings, pinning, inline `#tags`,
/// completion progress, and tailored layouts across all five Island footprints.
public struct JadeNoteDeckModel: Codable, Sendable, Equatable {
    public let layout: JadeNoteDeckLayout
    public let status: JadeNoteDeckStatus
    public let title: String
    public let draft: String
    public let placeholder: String
    public let items: [JadeNoteDeckItem]
    public let totalCount: Int
    public let activeCount: Int
    public let doneCount: Int
    public let pinnedCount: Int
    public let showCompleted: Bool
    public let isPreviewMode: Bool
    public let acceptedDraftID: String?
    public let addActionID: String
    public let toggleActionPrefix: String
    public let pinActionPrefix: String
    public let deleteActionPrefix: String
    public let copyActionID: String
    public let saveToDeskActionID: String
    public let clearDoneActionID: String

    public init(
        layout: JadeNoteDeckLayout,
        status: JadeNoteDeckStatus,
        title: String,
        draft: String = "",
        placeholder: String = "quicknote.input.placeholder",
        items: [JadeNoteDeckItem] = [],
        totalCount: Int = 0,
        activeCount: Int = 0,
        doneCount: Int = 0,
        pinnedCount: Int = 0,
        showCompleted: Bool = true,
        isPreviewMode: Bool = false,
        acceptedDraftID: String? = nil,
        addActionID: String = "quicknote.add",
        toggleActionPrefix: String = "toggle:note.",
        pinActionPrefix: String = "quicknote.pin.",
        deleteActionPrefix: String = "quicknote.delete.",
        copyActionID: String = "quicknote.copy",
        saveToDeskActionID: String = "quicknote.saveToDesk",
        clearDoneActionID: String = "quicknote.clearDone"
    ) {
        self.layout = layout
        self.status = status
        self.title = title
        self.draft = draft
        self.placeholder = placeholder
        self.items = items
        self.totalCount = totalCount
        self.activeCount = activeCount
        self.doneCount = doneCount
        self.pinnedCount = pinnedCount
        self.showCompleted = showCompleted
        self.isPreviewMode = isPreviewMode
        self.acceptedDraftID = acceptedDraftID
        self.addActionID = addActionID
        self.toggleActionPrefix = toggleActionPrefix
        self.pinActionPrefix = pinActionPrefix
        self.deleteActionPrefix = deleteActionPrefix
        self.copyActionID = copyActionID
        self.saveToDeskActionID = saveToDeskActionID
        self.clearDoneActionID = clearDoneActionID
    }
}

/// Runtime state of the Obsidian Gold Menu Bar deck (`敛星`, ADR-033).
public enum JadeMenuBarDeckStatus: String, Codable, Sendable, Equatable {
    case active
    case needsAccessibility
    case mistRedacted
}

/// Visual tone for the active menu-bar hiding engine indicator dot.
public enum JadeMenuBarDeckEngineTone: String, Codable, Sendable, Equatable {
    case jade
    case amber
    case muted
}

/// Visibility tier of an application managed by 敛星 (`MB-P1-01`, pure Foundation `BKD-01`).
public enum JadeMenuBarAppTier: String, Codable, Sendable, Equatable {
    /// Always visible in the top system menu bar and exempt from auto-hide.
    case pinnedVisible
    /// Collected (hidden in normal state; revealed when Temporary Reveal is active).
    case collected
    /// Always hidden even while Temporary Reveal is active (accessible on demand via 敛星).
    case alwaysHidden
}

/// Visual layout mode for 敛星's Obsidian Gold deck (`MB-P3-01`, pure Foundation `BKD-01`).
public enum JadeMenuBarDeckDisplayMode: String, Codable, Sendable, Equatable, CaseIterable {
    /// Two-column detailed application tiles with name, tier badge, and sub-item counters.
    case detailedList
    /// Compact Obsidian Gold icon star-grid (7–10 native icons per row) fitting 24+ apps on first screen.
    case compactStarGrid
}

/// View-only status filter for 敛星's Obsidian Gold deck (`MB-P3-03`, pure Foundation `BKD-01`).
/// Filtering changes presentation only and never mutates hiding engine state.
public enum JadeMenuBarDeckFilterMode: String, Codable, Sendable, Equatable, CaseIterable {
    /// All known applications (running + collapsible not-running history).
    case all
    /// Currently running applications only.
    case running
    /// Applications classified into `.collected` or `.alwaysHidden`.
    case collected
}

/// Individual status item belonging to a multi-item application (`MB-P1-04`, pure Foundation `BKD-01`).
public struct JadeMenuBarDeckSubItem: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let title: String
    public let itemIndex: Int
    public let isOverflowed: Bool

    public init(
        id: String,
        title: String,
        itemIndex: Int,
        isOverflowed: Bool = false
    ) {
        self.id = id
        self.title = title
        self.itemIndex = itemIndex
        self.isOverflowed = isOverflowed
    }
}

/// Single application tile displayed inside `JadeObsidianMenuBarDeckView` (pure Foundation, `BKD-01`).
public struct JadeMenuBarDeckAppItem: Codable, Sendable, Equatable, Identifiable {
    public var id: String { bundleID }
    public let bundleID: String
    public let appName: String
    public let appBundlePath: String?
    public let isHidden: Bool
    public let tier: JadeMenuBarAppTier
    public let isFavoritePinned: Bool
    public let isRunning: Bool
    public let isOverflowed: Bool
    public let itemCount: Int
    public let primaryItemID: String?
    public let subItems: [JadeMenuBarDeckSubItem]
    /// Precomputed offline search tokens (lowercase pinyin full, pinyin initials, English word initials).
    public let searchTokens: String

    public init(
        bundleID: String,
        appName: String,
        appBundlePath: String? = nil,
        isHidden: Bool,
        tier: JadeMenuBarAppTier? = nil,
        isFavoritePinned: Bool = false,
        isRunning: Bool,
        isOverflowed: Bool,
        itemCount: Int,
        primaryItemID: String?,
        subItems: [JadeMenuBarDeckSubItem] = [],
        searchTokens: String = ""
    ) {
        let resolvedTier = tier ?? (isHidden ? .collected : .pinnedVisible)
        self.bundleID = bundleID
        self.appName = appName
        self.appBundlePath = appBundlePath
        self.isHidden = resolvedTier != .pinnedVisible
        self.tier = resolvedTier
        self.isFavoritePinned = isFavoritePinned
        self.isRunning = isRunning
        self.isOverflowed = isOverflowed
        self.itemCount = itemCount
        self.primaryItemID = primaryItemID
        self.subItems = subItems
        self.searchTokens = searchTokens
    }
}

/// Complete declarative payload for the native Obsidian Gold 敛星 menu-bar compartment (`ADR-033`).
public struct JadeMenuBarDeckModel: Codable, Sendable, Equatable {
    public let status: JadeMenuBarDeckStatus
    public let titleKey: String
    public let engineStatusKey: String
    public let engineTone: JadeMenuBarDeckEngineTone
    public let installWarningKey: String?
    public let searchQuery: String
    public let isTemporarilyRevealed: Bool
    public let hiddenCount: Int
    public let totalCount: Int
    public let items: [JadeMenuBarDeckAppItem]
    public let scanActionID: String
    public let toggleRevealActionID: String
    public let requestAccessibilityActionID: String
    public let pressActionPrefix: String
    public let toggleHideActionPrefix: String
    public let setTierActionPrefix: String
    public let togglePinFavoriteActionPrefix: String
    public let moveFavoriteUpActionPrefix: String
    public let moveFavoriteDownActionPrefix: String
    public let autoFocusSearchToken: UInt64
    public let displayMode: JadeMenuBarDeckDisplayMode
    public let uninstalledCount: Int
    public let setDisplayModeActionPrefix: String
    public let cleanupUninstalledActionID: String

    public init(
        status: JadeMenuBarDeckStatus,
        titleKey: String = "plugin.menubar.widget.title",
        engineStatusKey: String = "plugin.menubar.status.drawerOnly",
        engineTone: JadeMenuBarDeckEngineTone = .muted,
        installWarningKey: String? = nil,
        searchQuery: String = "",
        isTemporarilyRevealed: Bool = false,
        hiddenCount: Int = 0,
        totalCount: Int = 0,
        items: [JadeMenuBarDeckAppItem] = [],
        scanActionID: String = "menubar.scan",
        toggleRevealActionID: String = "menubar.toggleReveal",
        requestAccessibilityActionID: String = "menubar.requestAccessibility",
        pressActionPrefix: String = "menubar.press:",
        toggleHideActionPrefix: String = "menubar.hideApp:",
        setTierActionPrefix: String = "menubar.setTier:",
        togglePinFavoriteActionPrefix: String = "menubar.togglePin:",
        moveFavoriteUpActionPrefix: String = "menubar.movePinUp:",
        moveFavoriteDownActionPrefix: String = "menubar.movePinDown:",
        autoFocusSearchToken: UInt64 = 0,
        displayMode: JadeMenuBarDeckDisplayMode = .detailedList,
        uninstalledCount: Int = 0,
        setDisplayModeActionPrefix: String = "menubar.setDisplayMode:",
        cleanupUninstalledActionID: String = "menubar.cleanupUninstalled"
    ) {
        self.status = status
        self.titleKey = titleKey
        self.engineStatusKey = engineStatusKey
        self.engineTone = engineTone
        self.installWarningKey = installWarningKey
        self.searchQuery = searchQuery
        self.isTemporarilyRevealed = isTemporarilyRevealed
        self.hiddenCount = hiddenCount
        self.totalCount = totalCount
        self.items = items
        self.scanActionID = scanActionID
        self.toggleRevealActionID = toggleRevealActionID
        self.requestAccessibilityActionID = requestAccessibilityActionID
        self.pressActionPrefix = pressActionPrefix
        self.toggleHideActionPrefix = toggleHideActionPrefix
        self.setTierActionPrefix = setTierActionPrefix
        self.togglePinFavoriteActionPrefix = togglePinFavoriteActionPrefix
        self.moveFavoriteUpActionPrefix = moveFavoriteUpActionPrefix
        self.moveFavoriteDownActionPrefix = moveFavoriteDownActionPrefix
        self.autoFocusSearchToken = autoFocusSearchToken
        self.displayMode = displayMode
        self.uninstalledCount = uninstalledCount
        self.setDisplayModeActionPrefix = setDisplayModeActionPrefix
        self.cleanupUninstalledActionID = cleanupUninstalledActionID
    }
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
        progress: Double? = nil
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
        openCalendarAppActionID: String = "calendar.openCalendarApp"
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
        self.showsCardFrame = showsCardFrame
    }

    private enum CodingKeys: String, CodingKey {
        case layout, status, locationName, regionSubtitle, condition, conditionLabel
        case temperatureLabel, feelsLikeLabel, highLowLabel, statusBadge, updatedLabel
        case solarProgress, sunriseLabel, sunsetLabel
        case hourly, daily, metrics, cities
        case refreshActionID, nextCityActionID, cycleSceneActionID, toggleUnitActionID, locateActionID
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

    public init(
        layout: JadeFlowDeckLayout = .wide2x1,
        status: JadeFlowDeckStatus = .active,
        title: String = "island.widget.flowQuickRuns.title",
        items: [JadeFlowDeckItem] = [],
        totalCount: Int = 0,
        runningWorkflowName: String? = nil,
        lastRunSummary: JadeFlowDeckLastRun? = nil,
        openStudioActionID: String = "openStudio",
        isPreviewMode: Bool = false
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
    /// Rich native Obsidian Gold atmospheric weather observatory deck (`晴岚` & third-party climate plugins).
    case weatherDeck(id: String, model: JadeWeatherDeckModel)
    /// Rich native Obsidian Gold Live Activities & system pulse deck (`知微`, ADR-034).
    case livePulseDeck(id: String, model: JadeLivePulseDeckModel)
    /// Rich native Obsidian Gold serial workflow launcher deck (`织流`).
    case flowDeck(id: String, model: JadeFlowDeckModel)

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
             .flowDeck(let id, _):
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

    public init(
        title: String,
        subtitle: String? = nil,
        iconName: String = "plugins",
        nodes: [JadeDeclarativeNode],
        revision: UInt64 = 1
    ) {
        self.title = title
        self.subtitle = subtitle
        self.iconName = iconName
        self.nodes = nodes
        self.revision = revision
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
