import Foundation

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
    public let onlineLyricsAuthorized: Bool
    public let openNetworkSettingsActionID: String
    /// Exact Menu Bar Control Center footprint (`2×1` / `2×2` / `4×1` / `4×2`) when rendered inside Control Center (`ADR-039`).
    public let controlCenterTileSize: ControlCenterTileSize?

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
        cyclePlaybackModeActionID: String = "media.cyclePlaybackMode",
        onlineLyricsAuthorized: Bool = true,
        openNetworkSettingsActionID: String = "media.openNetworkSettings",
        controlCenterTileSize: ControlCenterTileSize? = nil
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
        self.onlineLyricsAuthorized = onlineLyricsAuthorized
        self.openNetworkSettingsActionID = openNetworkSettingsActionID
        self.controlCenterTileSize = controlCenterTileSize
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.layout = try container.decode(JadeMediaDeckLayout.self, forKey: .layout)
        self.status = try container.decode(JadeMediaPlaybackStatus.self, forKey: .status)
        self.title = try container.decode(String.self, forKey: .title)
        self.subtitle = try container.decodeIfPresent(String.self, forKey: .subtitle)
        self.album = try container.decodeIfPresent(String.self, forKey: .album)
        self.sourceName = try container.decodeIfPresent(String.self, forKey: .sourceName)
        self.sourceIconName = try container.decodeIfPresent(String.self, forKey: .sourceIconName) ?? "music"
        self.artworkBase64 = try container.decodeIfPresent(String.self, forKey: .artworkBase64)
        self.artworkAppPath = try container.decodeIfPresent(String.self, forKey: .artworkAppPath)
        self.ambientHex = try container.decodeIfPresent(String.self, forKey: .ambientHex)
        self.isAppIconFallback = try container.decodeIfPresent(Bool.self, forKey: .isAppIconFallback) ?? false
        self.duration = try container.decodeIfPresent(Double.self, forKey: .duration)
        self.position = try container.decodeIfPresent(Double.self, forKey: .position)
        self.positionCapturedAtEpoch = try container.decodeIfPresent(Double.self, forKey: .positionCapturedAtEpoch)
        self.supportsSeek = try container.decodeIfPresent(Bool.self, forKey: .supportsSeek) ?? false
        self.supportsTransport = try container.decodeIfPresent(Bool.self, forKey: .supportsTransport) ?? true
        self.lyrics = try container.decodeIfPresent([JadeMediaDeckLyricEntry].self, forKey: .lyrics) ?? []
        self.previousLyric = try container.decodeIfPresent(String.self, forKey: .previousLyric)
        self.currentLyric = try container.decodeIfPresent(String.self, forKey: .currentLyric)
        self.nextLyric = try container.decodeIfPresent(String.self, forKey: .nextLyric)
        self.showsLyricsMode = try container.decodeIfPresent(Bool.self, forKey: .showsLyricsMode) ?? false
        self.waveformSeeds = try container.decodeIfPresent([Double].self, forKey: .waveformSeeds) ?? []
        self.previousActionID = try container.decodeIfPresent(String.self, forKey: .previousActionID) ?? "media.previous"
        self.previousActionTitle = try container.decodeIfPresent(String.self, forKey: .previousActionTitle) ?? "media.action.previous"
        self.previousActionIconName = try container.decodeIfPresent(String.self, forKey: .previousActionIconName) ?? "skipPrevious"
        self.playPauseActionID = try container.decodeIfPresent(String.self, forKey: .playPauseActionID) ?? "media.playPause"
        self.playPauseActionTitle = try container.decodeIfPresent(String.self, forKey: .playPauseActionTitle) ?? "media.action.play"
        self.playPauseActionIconName = try container.decodeIfPresent(String.self, forKey: .playPauseActionIconName) ?? "play"
        self.nextActionID = try container.decodeIfPresent(String.self, forKey: .nextActionID) ?? "media.next"
        self.nextActionTitle = try container.decodeIfPresent(String.self, forKey: .nextActionTitle) ?? "media.action.next"
        self.nextActionIconName = try container.decodeIfPresent(String.self, forKey: .nextActionIconName) ?? "skipNext"
        self.seekActionID = try container.decodeIfPresent(String.self, forKey: .seekActionID) ?? "media.seek"
        self.toggleLyricsActionID = try container.decodeIfPresent(String.self, forKey: .toggleLyricsActionID) ?? "media.toggleLyrics"
        self.openAppActionID = try container.decodeIfPresent(String.self, forKey: .openAppActionID) ?? "media.openPlayer"
        self.refreshActionID = try container.decodeIfPresent(String.self, forKey: .refreshActionID) ?? "media.refresh"
        self.openSettingsActionID = try container.decodeIfPresent(String.self, forKey: .openSettingsActionID) ?? "media.openSettings"
        self.playbackMode = try container.decodeIfPresent(JadeMediaPlaybackMode.self, forKey: .playbackMode) ?? .shuffle
        self.cyclePlaybackModeActionID = try container.decodeIfPresent(String.self, forKey: .cyclePlaybackModeActionID) ?? "media.cyclePlaybackMode"
        self.onlineLyricsAuthorized = try container.decodeIfPresent(Bool.self, forKey: .onlineLyricsAuthorized) ?? true
        self.openNetworkSettingsActionID = try container.decodeIfPresent(String.self, forKey: .openNetworkSettingsActionID) ?? "media.openNetworkSettings"
        self.controlCenterTileSize = try container.decodeIfPresent(ControlCenterTileSize.self, forKey: .controlCenterTileSize)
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
    public let toggleShowCompletedActionID: String
    public let controlCenterTileSize: ControlCenterTileSize?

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
        clearDoneActionID: String = "quicknote.clearDone",
        toggleShowCompletedActionID: String = "quicknote.toggleShowCompleted",
        controlCenterTileSize: ControlCenterTileSize? = nil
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
        self.toggleShowCompletedActionID = toggleShowCompletedActionID
        self.controlCenterTileSize = controlCenterTileSize
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.layout = try container.decode(JadeNoteDeckLayout.self, forKey: .layout)
        self.status = try container.decode(JadeNoteDeckStatus.self, forKey: .status)
        self.title = try container.decode(String.self, forKey: .title)
        self.draft = try container.decodeIfPresent(String.self, forKey: .draft) ?? ""
        self.placeholder = try container.decodeIfPresent(String.self, forKey: .placeholder) ?? "quicknote.input.placeholder"
        self.items = try container.decodeIfPresent([JadeNoteDeckItem].self, forKey: .items) ?? []
        self.totalCount = try container.decodeIfPresent(Int.self, forKey: .totalCount) ?? 0
        self.activeCount = try container.decodeIfPresent(Int.self, forKey: .activeCount) ?? 0
        self.doneCount = try container.decodeIfPresent(Int.self, forKey: .doneCount) ?? 0
        self.pinnedCount = try container.decodeIfPresent(Int.self, forKey: .pinnedCount) ?? 0
        self.showCompleted = try container.decodeIfPresent(Bool.self, forKey: .showCompleted) ?? true
        self.isPreviewMode = try container.decodeIfPresent(Bool.self, forKey: .isPreviewMode) ?? false
        self.acceptedDraftID = try container.decodeIfPresent(String.self, forKey: .acceptedDraftID)
        self.addActionID = try container.decodeIfPresent(String.self, forKey: .addActionID) ?? "quicknote.add"
        self.toggleActionPrefix = try container.decodeIfPresent(String.self, forKey: .toggleActionPrefix) ?? "toggle:note."
        self.pinActionPrefix = try container.decodeIfPresent(String.self, forKey: .pinActionPrefix) ?? "quicknote.pin."
        self.deleteActionPrefix = try container.decodeIfPresent(String.self, forKey: .deleteActionPrefix) ?? "quicknote.delete."
        self.copyActionID = try container.decodeIfPresent(String.self, forKey: .copyActionID) ?? "quicknote.copy"
        self.saveToDeskActionID = try container.decodeIfPresent(String.self, forKey: .saveToDeskActionID) ?? "quicknote.saveToDesk"
        self.clearDoneActionID = try container.decodeIfPresent(String.self, forKey: .clearDoneActionID) ?? "quicknote.clearDone"
        self.toggleShowCompletedActionID = try container.decodeIfPresent(String.self, forKey: .toggleShowCompletedActionID) ?? "quicknote.toggleShowCompleted"
        self.controlCenterTileSize = try container.decodeIfPresent(ControlCenterTileSize.self, forKey: .controlCenterTileSize)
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

/// Adaptive spatial footprint layout for the native Obsidian Gold & Song Celadon 敛星 Star-Vault deck (`ADR-033`, `ADR-039`).
public enum JadeMenuBarDeckLayout: String, Codable, Sendable, Equatable {
    case compact1x1
    case wide2x1
    case tall1x2
    case canvas2x2
    case compartment
    case standalonePopover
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
    public let layout: JadeMenuBarDeckLayout?
    public let controlCenterTileSize: ControlCenterTileSize?
    public let openDropdownActionID: String?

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
        cleanupUninstalledActionID: String = "menubar.cleanupUninstalled",
        layout: JadeMenuBarDeckLayout? = nil,
        controlCenterTileSize: ControlCenterTileSize? = nil,
        openDropdownActionID: String? = "menubar.openDropdown"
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
        self.layout = layout
        self.controlCenterTileSize = controlCenterTileSize
        self.openDropdownActionID = openDropdownActionID
    }
}
