import Foundation

// MARK: - Menu Bar Control Center Plugin & Layout Contracts (`ADR-039`, pure Foundation / `BKD-01`)

/// Standard tile footprints inside the 4-column Liquid Celadon Control Center grid (`ADR-039`).
public enum ControlCenterTileSize: String, Codable, CaseIterable, Sendable, Equatable, Identifiable {
    /// 1 column × 1 row (`~70.5 × 70 pt`): compact icon toggle or instant launcher.
    case small1x1
    /// 2 columns × 1 row (`~151 × 70 pt`): iconic macOS Control Center pill with circle glyph, title, status & optional drill-down.
    case pill2x1
    /// 2 columns × 2 rows (`~151 × 150 pt`): rich interactive mini-card (Now Playing, Weather, Quick Note, Calendar, Timer).
    case card2x2
    /// 4 columns × 1 row (`~312 × 64 pt`): full-width slider bar (Volume / Brightness / Backlight) or wide status strip.
    case bar4x1
    /// 4 columns × 2 rows (`~312 × 150 pt`): full-width rich plugin card (Lianxing Star Grid, Expanded Media / Weather / Live Pulse).
    case wide4x2

    public var id: String { rawValue }

    /// Logical horizontal column span in the 4-column grid (`1`, `2`, or `4`).
    public var columnSpan: Int {
        switch self {
        case .small1x1: 1
        case .pill2x1, .card2x2: 2
        case .bar4x1, .wide4x2: 4
        }
    }

    /// Logical vertical row span in the grid (`1` or `2`).
    public var rowSpan: Int {
        switch self {
        case .small1x1, .pill2x1, .bar4x1: 1
        case .card2x2, .wide4x2: 2
        }
    }

    /// Compact grid-dimension badge (`1×1`, `2×1`, `2×2`, `4×1`, `4×2`) for Edit Controls.
    public var shortGridLabel: String {
        switch self {
        case .small1x1: "1×1"
        case .pill2x1: "2×1"
        case .card2x2: "2×2"
        case .bar4x1: "4×1"
        case .wide4x2: "4×2"
        }
    }

    /// Maps a Control Center tile footprint onto an equivalent `IslandWidgetSize` for seamless widget reuse.
    public var correspondingIslandWidgetSize: IslandWidgetSize {
        switch self {
        case .small1x1: .small1x1
        case .pill2x1: .wide2x1
        case .card2x2: .canvas2x2
        case .bar4x1: .wide2x1
        case .wide4x2: .canvas2x2
        }
    }
}

/// Semantic interaction archetype for a Control Center control (`ADR-039`).
public enum ControlCenterControlKind: String, Codable, CaseIterable, Sendable, Equatable {
    /// Stateful binary switch rendered as a Jade toggle tile or capsule.
    case toggle
    /// One-shot trigger action (capture, open window, refresh, run preset).
    case action
    /// Continuous numeric range slider (`0...1`, rendered full-width with `JadeSlider`).
    case slider
    /// Pill/button with an inline drill-down sub-panel inside the Control Center (`>` chevron).
    case menuModule
    /// Rich interactive card backed either by `linkedIslandWidgetID` or `JadeDeclarativeViewSnapshot`.
    case widgetCard
}

/// Option row rendered inside an inline Control Center drill-down sub-panel (`ADR-039`).
public struct ControlCenterDetailOption: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let title: String
    public let subtitle: String?
    public let iconName: String?
    public let shortcut: String?
    public let isSelected: Bool
    public let isEnabled: Bool
    public let isDestructive: Bool
    public let dismissesOnSelect: Bool
    public let isSectionHeader: Bool
    public let isDivider: Bool

    public init(
        id: String,
        title: String,
        subtitle: String? = nil,
        iconName: String? = nil,
        shortcut: String? = nil,
        isSelected: Bool = false,
        isEnabled: Bool = true,
        isDestructive: Bool = false,
        dismissesOnSelect: Bool = false,
        isSectionHeader: Bool = false,
        isDivider: Bool = false
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.iconName = iconName
        self.shortcut = shortcut
        self.isSelected = isSelected
        self.isEnabled = isEnabled
        self.isDestructive = isDestructive
        self.dismissesOnSelect = dismissesOnSelect
        self.isSectionHeader = isSectionHeader
        self.isDivider = isDivider
    }

    public static func divider(id: String) -> ControlCenterDetailOption {
        ControlCenterDetailOption(id: "divider:\(id)", title: "", isEnabled: false, isDivider: true)
    }

    public static func section(id: String, title: String) -> ControlCenterDetailOption {
        ControlCenterDetailOption(id: "section:\(id)", title: title, isEnabled: false, isSectionHeader: true)
    }

    enum CodingKeys: String, CodingKey {
        case id, title, subtitle, iconName, shortcut, isSelected, isEnabled
        case isDestructive, dismissesOnSelect, isSectionHeader, isDivider
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decode(String.self, forKey: .id)
        self.title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        self.subtitle = try c.decodeIfPresent(String.self, forKey: .subtitle)
        self.iconName = try c.decodeIfPresent(String.self, forKey: .iconName)
        self.shortcut = try c.decodeIfPresent(String.self, forKey: .shortcut)
        self.isSelected = try c.decodeIfPresent(Bool.self, forKey: .isSelected) ?? false
        self.isEnabled = try c.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
        self.isDestructive = try c.decodeIfPresent(Bool.self, forKey: .isDestructive) ?? false
        self.dismissesOnSelect = try c.decodeIfPresent(Bool.self, forKey: .dismissesOnSelect) ?? false
        self.isSectionHeader = try c.decodeIfPresent(Bool.self, forKey: .isSectionHeader) ?? false
        self.isDivider = try c.decodeIfPresent(Bool.self, forKey: .isDivider) ?? false
    }
}

/// Static descriptor contributed by built-in or external plugins to WeavePivot's Menu Bar Control Center (`ADR-039`).
/// Readable without activating dormant plugins so the Edit Controls library stays 0% idle overhead.
public struct ControlCenterControlDescriptor: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let pluginID: String
    public let titleKey: String
    public let iconName: String
    public let kind: ControlCenterControlKind
    public let supportedSizes: [ControlCenterTileSize]
    public let defaultSize: ControlCenterTileSize
    public let defaultPinned: Bool
    public let dismissesOnTrigger: Bool
    public let isSensitive: Bool
    public let accentTone: JadeDeclarativeTone
    public let linkedIslandWidgetID: String?
    public let order: Int

    public init(
        id: String,
        pluginID: String,
        titleKey: String,
        iconName: String = "plugins",
        kind: ControlCenterControlKind,
        supportedSizes: [ControlCenterTileSize]? = nil,
        defaultSize: ControlCenterTileSize? = nil,
        defaultPinned: Bool = false,
        dismissesOnTrigger: Bool? = nil,
        isSensitive: Bool = false,
        accentTone: JadeDeclarativeTone = .emerald,
        linkedIslandWidgetID: String? = nil,
        order: Int = 50
    ) {
        self.id = id
        self.pluginID = pluginID
        self.titleKey = titleKey
        self.iconName = iconName
        self.kind = kind
        let fallbackSizes: [ControlCenterTileSize] = switch kind {
        case .toggle: [.pill2x1, .small1x1]
        case .action: [.small1x1, .pill2x1]
        case .slider: [.bar4x1]
        case .menuModule: [.pill2x1, .small1x1]
        case .widgetCard: [.card2x2, .wide4x2]
        }
        let rawSizes = (supportedSizes?.isEmpty == false) ? supportedSizes! : fallbackSizes
        var dedupedSizes: [ControlCenterTileSize] = []
        for size in rawSizes where !dedupedSizes.contains(size) {
            dedupedSizes.append(size)
        }
        self.supportedSizes = dedupedSizes
        if let defaultSize, dedupedSizes.contains(defaultSize) {
            self.defaultSize = defaultSize
        } else {
            self.defaultSize = dedupedSizes[0]
        }
        self.defaultPinned = defaultPinned
        self.dismissesOnTrigger = dismissesOnTrigger ?? (kind == .action)
        self.isSensitive = isSensitive
        self.accentTone = accentTone
        self.linkedIslandWidgetID = linkedIslandWidgetID
        self.order = order
    }

    enum CodingKeys: String, CodingKey {
        case id, pluginID, titleKey, iconName, kind, supportedSizes, defaultSize
        case defaultPinned, dismissesOnTrigger, isSensitive, accentTone, linkedIslandWidgetID, order
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let id = try c.decode(String.self, forKey: .id)
        let pluginID = try c.decodeIfPresent(String.self, forKey: .pluginID) ?? ""
        let titleKey = try c.decode(String.self, forKey: .titleKey)
        let iconName = try c.decodeIfPresent(String.self, forKey: .iconName) ?? "plugins"
        let kind = try c.decodeIfPresent(ControlCenterControlKind.self, forKey: .kind) ?? .action
        let supportedSizes = try c.decodeIfPresent([ControlCenterTileSize].self, forKey: .supportedSizes)
        let defaultSize = try c.decodeIfPresent(ControlCenterTileSize.self, forKey: .defaultSize)
        let defaultPinned = try c.decodeIfPresent(Bool.self, forKey: .defaultPinned) ?? false
        let dismissesOnTrigger = try c.decodeIfPresent(Bool.self, forKey: .dismissesOnTrigger)
        let isSensitive = try c.decodeIfPresent(Bool.self, forKey: .isSensitive) ?? false
        let accentTone = try c.decodeIfPresent(JadeDeclarativeTone.self, forKey: .accentTone) ?? .emerald
        let linkedIslandWidgetID = try c.decodeIfPresent(String.self, forKey: .linkedIslandWidgetID)
        let order = try c.decodeIfPresent(Int.self, forKey: .order) ?? 50
        self.init(
            id: id,
            pluginID: pluginID,
            titleKey: titleKey,
            iconName: iconName,
            kind: kind,
            supportedSizes: supportedSizes,
            defaultSize: defaultSize,
            defaultPinned: defaultPinned,
            dismissesOnTrigger: dismissesOnTrigger,
            isSensitive: isSensitive,
            accentTone: accentTone,
            linkedIslandWidgetID: linkedIslandWidgetID,
            order: order
        )
    }

    /// Re-stamps `pluginID`, blocks reserved `builtin.` control/widget prefixes, and forces `defaultPinned = false`
    /// so external `.weaveplugin` bundles can never hijack the user's Control Center without explicit opt-in.
    public func sanitizedForExternalPlugin(ownerPluginID: String) -> ControlCenterControlDescriptor? {
        let trimmedID = id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedID.isEmpty, !trimmedID.hasPrefix("builtin.") else { return nil }
        let safeLinkedWidgetID: String? = linkedIslandWidgetID.flatMap { raw in
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !trimmed.hasPrefix("builtin.") else { return nil }
            return trimmed
        }
        return ControlCenterControlDescriptor(
            id: trimmedID,
            pluginID: ownerPluginID,
            titleKey: titleKey,
            iconName: iconName,
            kind: kind,
            supportedSizes: supportedSizes,
            defaultSize: defaultSize,
            defaultPinned: false,
            dismissesOnTrigger: dismissesOnTrigger,
            isSensitive: isSensitive,
            accentTone: accentTone,
            linkedIslandWidgetID: safeLinkedWidgetID,
            order: max(50, order)
        )
    }

    /// Automatic backward-compatibility bridge converting a legacy `PluginMenuBarItemDescriptor`
    /// into an opt-in Control Center action/toggle descriptor.
    public static func bridgedLegacyMenuBarItem(
        _ item: PluginMenuBarItemDescriptor,
        pluginIconName: String?
    ) -> ControlCenterControlDescriptor {
        ControlCenterControlDescriptor(
            id: "legacy.menubar.\(item.pluginID).\(item.id)",
            pluginID: item.pluginID,
            titleKey: item.titleKey,
            iconName: pluginIconName ?? "plugins",
            kind: item.isChecked ? .toggle : .action,
            supportedSizes: [.pill2x1, .small1x1],
            defaultSize: .pill2x1,
            defaultPinned: false,
            dismissesOnTrigger: !item.isChecked,
            isSensitive: true,
            accentTone: .jade,
            linkedIslandWidgetID: nil,
            order: 90 + item.order
        )
    }

    /// Extracts the original legacy `PluginMenuBarItemDescriptor.id` when `id` was produced by `bridgedLegacyMenuBarItem`.
    public var legacyMenuBarItemID: String? {
        let prefix = "legacy.menubar.\(pluginID)."
        guard id.hasPrefix(prefix) else { return nil }
        return String(id.dropFirst(prefix.count))
    }
}

/// Live on-demand state snapshot rendered by the Control Center host (`ADR-039`, zero background polling).
public struct ControlCenterControlState: Codable, Sendable, Equatable {
    public let controlID: String
    public let titleOverride: String?
    public let subtitle: String?
    public let iconOverride: String?
    public let isActive: Bool
    public let isEnabled: Bool
    public let accentToneOverride: JadeDeclarativeTone?
    public let sliderValue: Double?
    public let sliderDisplayValue: String?
    public let sliderMinIconName: String?
    public let sliderMaxIconName: String?
    public let detailOptions: [ControlCenterDetailOption]
    public let cardSnapshot: JadeDeclarativeViewSnapshot?
    public let isMistRedacted: Bool

    public init(
        controlID: String,
        titleOverride: String? = nil,
        subtitle: String? = nil,
        iconOverride: String? = nil,
        isActive: Bool = false,
        isEnabled: Bool = true,
        accentToneOverride: JadeDeclarativeTone? = nil,
        sliderValue: Double? = nil,
        sliderDisplayValue: String? = nil,
        sliderMinIconName: String? = nil,
        sliderMaxIconName: String? = nil,
        detailOptions: [ControlCenterDetailOption] = [],
        cardSnapshot: JadeDeclarativeViewSnapshot? = nil,
        isMistRedacted: Bool = false
    ) {
        self.controlID = controlID
        self.titleOverride = titleOverride
        self.subtitle = subtitle
        self.iconOverride = iconOverride
        self.isActive = isActive
        self.isEnabled = isEnabled
        self.accentToneOverride = accentToneOverride
        self.sliderValue = sliderValue.map { min(1.0, max(0.0, $0)) }
        self.sliderDisplayValue = sliderDisplayValue
        self.sliderMinIconName = sliderMinIconName
        self.sliderMaxIconName = sliderMaxIconName
        self.detailOptions = detailOptions
        self.cardSnapshot = cardSnapshot
        self.isMistRedacted = isMistRedacted
    }

    public static func mistRedacted(controlID: String) -> ControlCenterControlState {
        ControlCenterControlState(
            controlID: controlID,
            subtitle: nil,
            isActive: false,
            isEnabled: false,
            isMistRedacted: true
        )
    }

    enum CodingKeys: String, CodingKey {
        case controlID, titleOverride, subtitle, iconOverride, isActive, isEnabled
        case accentToneOverride, sliderValue, sliderDisplayValue, sliderMinIconName, sliderMaxIconName
        case detailOptions, cardSnapshot, isMistRedacted
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            controlID: try c.decode(String.self, forKey: .controlID),
            titleOverride: try c.decodeIfPresent(String.self, forKey: .titleOverride),
            subtitle: try c.decodeIfPresent(String.self, forKey: .subtitle),
            iconOverride: try c.decodeIfPresent(String.self, forKey: .iconOverride),
            isActive: try c.decodeIfPresent(Bool.self, forKey: .isActive) ?? false,
            isEnabled: try c.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true,
            accentToneOverride: try c.decodeIfPresent(JadeDeclarativeTone.self, forKey: .accentToneOverride),
            sliderValue: try c.decodeIfPresent(Double.self, forKey: .sliderValue),
            sliderDisplayValue: try c.decodeIfPresent(String.self, forKey: .sliderDisplayValue),
            sliderMinIconName: try c.decodeIfPresent(String.self, forKey: .sliderMinIconName),
            sliderMaxIconName: try c.decodeIfPresent(String.self, forKey: .sliderMaxIconName),
            detailOptions: try c.decodeIfPresent([ControlCenterDetailOption].self, forKey: .detailOptions) ?? [],
            cardSnapshot: try c.decodeIfPresent(JadeDeclarativeViewSnapshot.self, forKey: .cardSnapshot),
            isMistRedacted: try c.decodeIfPresent(Bool.self, forKey: .isMistRedacted) ?? false
        )
    }
}

/// User interaction payload dispatched to a `ControlCenterContributing` plugin (`ADR-039`).
public enum ControlCenterControlAction: Codable, Sendable, Equatable {
    case trigger
    case setBool(Bool)
    case setSlider(Double)
    case selectDetailOption(optionID: String)
    case declarativeEvent(JadeDeclarativeActionEvent)
}

/// Pure Foundation protocol allowing any built-in or external plugin to contribute toggles, actions,
/// sliders, drill-down modules, and live feature cards to WeavePivot's Menu Bar Control Center (`ADR-039`).
public protocol ControlCenterContributing: WeavePlugin {
    var controlCenterControls: [ControlCenterControlDescriptor] { get }
    func controlCenterState(
        for controlID: String,
        size: ControlCenterTileSize,
        mistEnabled: Bool
    ) async -> ControlCenterControlState
    func performControlCenterAction(
        _ action: ControlCenterControlAction,
        controlID: String,
        size: ControlCenterTileSize
    ) async throws -> ControlCenterControlState?
}

public extension ControlCenterContributing {
    func controlCenterState(
        for controlID: String,
        size: ControlCenterTileSize,
        mistEnabled: Bool
    ) async -> ControlCenterControlState {
        ControlCenterControlState(controlID: controlID)
    }

    func performControlCenterAction(
        _ action: ControlCenterControlAction,
        controlID: String,
        size: ControlCenterTileSize
    ) async throws -> ControlCenterControlState? {
        nil
    }
}

// MARK: - Canonical Built-In Control Center Identifiers

/// Well-known built-in system and plugin Control Center IDs so `App/` views & defaults stay decoupled from `Plugins/*` (`BKD-08`).
public enum ControlCenterBuiltInID {
    public static let systemPluginID = "builtin.system"

    // System core controls
    public static let island = "builtin.system.cc.island"
    public static let weft = "builtin.system.cc.weft"
    public static let themeToggle = "builtin.system.cc.theme"
    public static let openDesk = "builtin.system.cc.desk"
    public static let workspaceProfile = "builtin.system.cc.profile"

    // Built-in plugin controls
    public static let captureModule = "builtin.capture.cc.capture"
    public static let captureScroll = "builtin.capture.cc.scroll"
    public static let captureRecord = "builtin.capture.cc.record"

    public static let clipboardModule = "builtin.clipboard.cc.recording"
    public static let mistShield = "builtin.clipboard.cc.mist"
    public static let clipboardSkipNext = "builtin.clipboard.cc.skipNext"

    public static let mediaNowPlaying = "builtin.media.cc.nowPlaying"

    public static let menuBarReveal = "builtin.menubar.cc.reveal"
    public static let menuBarScan = "builtin.menubar.cc.scan"
    public static let menuBarDrawer = "builtin.menubar.cc.drawer"

    public static let zhiweiVolume = "builtin.zhiwei.cc.volume"
    public static let zhiweiBrightness = "builtin.zhiwei.cc.brightness"
    public static let zhiweiBacklight = "builtin.zhiwei.cc.backlight"
    public static let zhiweiMicMute = "builtin.zhiwei.cc.micMute"
    public static let zhiweiFocusQuiet = "builtin.zhiwei.cc.focusQuiet"
    public static let zhiweiTimer = "builtin.zhiwei.cc.timer"
    public static let zhiweiHeadset = "builtin.zhiwei.cc.headset"
    public static let zhiweiLivePulse = "builtin.zhiwei.cc.livePulse"

    public static let flowQuickRun = "builtin.flow.cc.quickRun"
    public static let flowCard = "builtin.flow.cc.card"

    public static let calendarAgenda = "builtin.calendar.cc.agenda"
    public static let quickNoteCard = "builtin.quicknote.cc.notes"

    public static let translateQuick = "builtin.translate.cc.quick"
    public static let translateCard = "builtin.translate.cc.card"

    public static let toolboxOCR = "builtin.archiveConvert.cc.ocr"
    public static let toolboxOpen = "builtin.archiveConvert.cc.open"

    /// Static descriptors for WeavePivot's built-in host controls (always available in Control Center).
    public static var systemDescriptors: [ControlCenterControlDescriptor] {
        [
            ControlCenterControlDescriptor(
                id: island,
                pluginID: systemPluginID,
                titleKey: "controlCenter.system.island",
                iconName: "weaveIsland",
                kind: .menuModule,
                supportedSizes: [.small1x1, .pill2x1],
                defaultSize: .small1x1,
                defaultPinned: true,
                dismissesOnTrigger: true,
                isSensitive: false,
                accentTone: .jade,
                order: 5
            ),
            ControlCenterControlDescriptor(
                id: themeToggle,
                pluginID: systemPluginID,
                titleKey: "controlCenter.system.theme",
                iconName: "sunHorizon",
                kind: .toggle,
                supportedSizes: [.small1x1, .pill2x1],
                defaultSize: .small1x1,
                defaultPinned: true,
                dismissesOnTrigger: false,
                isSensitive: false,
                accentTone: .amber,
                order: 6
            ),
            ControlCenterControlDescriptor(
                id: weft,
                pluginID: systemPluginID,
                titleKey: "controlCenter.system.weft",
                iconName: "goldenWeft",
                kind: .action,
                supportedSizes: [.small1x1, .pill2x1],
                defaultSize: .small1x1,
                defaultPinned: true,
                dismissesOnTrigger: true,
                isSensitive: true,
                accentTone: .amber,
                order: 7
            ),
            ControlCenterControlDescriptor(
                id: openDesk,
                pluginID: systemPluginID,
                titleKey: "controlCenter.system.desk",
                iconName: "desk",
                kind: .action,
                supportedSizes: [.small1x1, .pill2x1],
                defaultSize: .small1x1,
                defaultPinned: true,
                dismissesOnTrigger: true,
                isSensitive: false,
                accentTone: .emerald,
                order: 8
            ),
            ControlCenterControlDescriptor(
                id: workspaceProfile,
                pluginID: systemPluginID,
                titleKey: "controlCenter.system.profile",
                iconName: "workspaceProfiles",
                kind: .menuModule,
                supportedSizes: [.pill2x1, .small1x1],
                defaultSize: .pill2x1,
                defaultPinned: false,
                dismissesOnTrigger: false,
                isSensitive: false,
                accentTone: .blue,
                order: 9
            ),
        ]
    }
}

// MARK: - Persisted Layout Preferences & 4-Column Packing Solver

/// Single user-pinned control inside WeavePivot's Menu Bar Control Center (`ADR-039`).
public struct ControlCenterPlacementConfig: Codable, Sendable, Equatable, Identifiable {
    public var id: String { controlID }
    public let controlID: String
    public let pluginID: String
    public var size: ControlCenterTileSize

    public init(
        controlID: String,
        pluginID: String,
        size: ControlCenterTileSize
    ) {
        self.controlID = controlID
        self.pluginID = pluginID
        self.size = size
    }
}

/// Persisted user layout for WeavePivot's Menu Bar Control Center (`ADR-039`).
public struct ControlCenterPreferences: Codable, Sendable, Equatable {
    public static let maxPlacements = 24

    /// Curated 4-row initial layout inspired by macOS 26 Control Center:
    /// Row 1–2: Capture (2×1) + Clipboard (2×1) stacked beside Media Now Playing (2×2)
    /// Row 3:   Mist Shield (2×1) + Island (1×1) + Theme Toggle (1×1)
    /// Row 4:   Golden Weft (1×1) + Weave Desk (1×1) + Lianxing Reveal (1×1) + Quick Flow (1×1)
    public static let defaultPlacements: [ControlCenterPlacementConfig] = [
        ControlCenterPlacementConfig(
            controlID: ControlCenterBuiltInID.captureModule,
            pluginID: BuiltInPluginID.capture,
            size: .pill2x1
        ),
        ControlCenterPlacementConfig(
            controlID: ControlCenterBuiltInID.mediaNowPlaying,
            pluginID: BuiltInPluginID.mediaControl,
            size: .card2x2
        ),
        ControlCenterPlacementConfig(
            controlID: ControlCenterBuiltInID.clipboardModule,
            pluginID: BuiltInPluginID.clipboard,
            size: .pill2x1
        ),
        ControlCenterPlacementConfig(
            controlID: ControlCenterBuiltInID.mistShield,
            pluginID: BuiltInPluginID.clipboard,
            size: .pill2x1
        ),
        ControlCenterPlacementConfig(
            controlID: ControlCenterBuiltInID.island,
            pluginID: ControlCenterBuiltInID.systemPluginID,
            size: .small1x1
        ),
        ControlCenterPlacementConfig(
            controlID: ControlCenterBuiltInID.themeToggle,
            pluginID: ControlCenterBuiltInID.systemPluginID,
            size: .small1x1
        ),
        ControlCenterPlacementConfig(
            controlID: ControlCenterBuiltInID.weft,
            pluginID: ControlCenterBuiltInID.systemPluginID,
            size: .small1x1
        ),
        ControlCenterPlacementConfig(
            controlID: ControlCenterBuiltInID.openDesk,
            pluginID: ControlCenterBuiltInID.systemPluginID,
            size: .small1x1
        ),
        ControlCenterPlacementConfig(
            controlID: ControlCenterBuiltInID.menuBarReveal,
            pluginID: BuiltInPluginID.menuBar,
            size: .small1x1
        ),
        ControlCenterPlacementConfig(
            controlID: ControlCenterBuiltInID.flowQuickRun,
            pluginID: BuiltInPluginID.flow,
            size: .small1x1
        ),
    ]

    public static let defaults = ControlCenterPreferences(
        placements: defaultPlacements,
        hasUserCustomized: false
    )

    public var placements: [ControlCenterPlacementConfig]
    public var hasUserCustomized: Bool

    public init(
        placements: [ControlCenterPlacementConfig] = ControlCenterPreferences.defaultPlacements,
        hasUserCustomized: Bool = false
    ) {
        self.placements = placements
        self.hasUserCustomized = hasUserCustomized
    }

    enum CodingKeys: String, CodingKey {
        case placements, hasUserCustomized
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let decoded = try c.decodeIfPresent([ControlCenterPlacementConfig].self, forKey: .placements)
            ?? Self.defaultPlacements
        let customized = try c.decodeIfPresent(Bool.self, forKey: .hasUserCustomized) ?? false
        self.placements = decoded
        self.hasUserCustomized = customized
    }

    /// Deduplicates by `controlID`, caps placement count, and restores defaults if an uncustomized list is empty.
    public func sanitized() -> ControlCenterPreferences {
        var seen = Set<String>()
        var clean: [ControlCenterPlacementConfig] = []
        for item in placements {
            let trimmedID = item.controlID.trimmingCharacters(in: .whitespacesAndNewlines)
            let trimmedPlugin = item.pluginID.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedID.isEmpty, !trimmedPlugin.isEmpty, seen.insert(trimmedID).inserted else { continue }
            clean.append(ControlCenterPlacementConfig(controlID: trimmedID, pluginID: trimmedPlugin, size: item.size))
            if clean.count >= Self.maxPlacements { break }
        }
        if clean.isEmpty && !hasUserCustomized {
            clean = Self.defaultPlacements
        }
        return ControlCenterPreferences(placements: clean, hasUserCustomized: hasUserCustomized)
    }
}

/// Pure-Foundation rectangle representing one placed tile's coordinates inside the Control Center grid.
public struct ControlCenterGridRect: Sendable, Equatable {
    public let x: Double
    public let y: Double
    public let width: Double
    public let height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }
}

/// One placed tile with exact 2D cell coordinates and point geometry inside the 4-column Control Center grid.
public struct ControlCenterPlacedTile: Sendable, Equatable, Identifiable {
    public var id: String { placement.id }
    public let placement: ControlCenterPlacementConfig
    public let column: Int
    public let row: Int
    public let columnSpan: Int
    public let rowSpan: Int
    public let rect: ControlCenterGridRect

    public init(
        placement: ControlCenterPlacementConfig,
        column: Int,
        row: Int,
        columnSpan: Int,
        rowSpan: Int,
        rect: ControlCenterGridRect
    ) {
        self.placement = placement
        self.column = column
        self.row = row
        self.columnSpan = columnSpan
        self.rowSpan = rowSpan
        self.rect = rect
    }
}

/// Deterministic 2D layout output of `ControlCenterGridSolver`.
public struct ControlCenterGridSolution: Sendable, Equatable {
    public let tiles: [ControlCenterPlacedTile]
    public let rowCount: Int
    public let contentWidth: Double
    public let contentHeight: Double

    public static let empty = ControlCenterGridSolution(
        tiles: [],
        rowCount: 0,
        contentWidth: ControlCenterGridSolver.gridContentWidth,
        contentHeight: 0
    )

    public init(
        tiles: [ControlCenterPlacedTile],
        rowCount: Int,
        contentWidth: Double,
        contentHeight: Double
    ) {
        self.tiles = tiles
        self.rowCount = rowCount
        self.contentWidth = contentWidth
        self.contentHeight = contentHeight
    }

    public var isEmpty: Bool { tiles.isEmpty }
}

/// Deterministic, zero-UI 4-column vertical bin-packing solver inspired by macOS 26 / iOS Control Center (`ADR-039`).
public enum ControlCenterGridSolver {
    public static let columns: Int = 4
    public static let panelWidth: Double = 356
    public static let outerPadding: Double = 14
    public static let spacing: Double = 12
    public static let gridContentWidth: Double = panelWidth - outerPadding * 2 // 328 pt
    public static let unitCellWidth: Double = (gridContentWidth - spacing * Double(columns - 1)) / Double(columns) // 73 pt
    public static let unitCellHeight: Double = 64

    /// Packs ordered placements row-major top-to-bottom across 4 columns with exact non-overlapping coordinates.
    public static func solve(
        placements: [ControlCenterPlacementConfig]
    ) -> ControlCenterGridSolution {
        guard !placements.isEmpty else { return .empty }

        var occupied: [[Bool]] = []
        var placed: [ControlCenterPlacedTile] = []

        func ensureRows(_ requiredCount: Int) {
            while occupied.count < requiredCount {
                occupied.append(Array(repeating: false, count: columns))
            }
        }

        func canPlace(col: Int, row: Int, w: Int, h: Int) -> Bool {
            guard col >= 0, row >= 0, col + w <= columns else { return false }
            ensureRows(row + h)
            for r in row..<(row + h) {
                for c in col..<(col + w) where occupied[r][c] {
                    return false
                }
            }
            return true
        }

        func markOccupied(col: Int, row: Int, w: Int, h: Int) {
            ensureRows(row + h)
            for r in row..<(row + h) {
                for c in col..<(col + w) {
                    occupied[r][c] = true
                }
            }
        }

        for placement in placements {
            let w = min(columns, max(1, placement.size.columnSpan))
            let h = max(1, placement.size.rowSpan)
            var found: (col: Int, row: Int)?
            var row = 0
            while found == nil {
                ensureRows(row + h)
                for col in 0...(columns - w) {
                    if canPlace(col: col, row: row, w: w, h: h) {
                        found = (col, row)
                        break
                    }
                }
                row += 1
            }
            if let slot = found {
                markOccupied(col: slot.col, row: slot.row, w: w, h: h)
                let x = Double(slot.col) * (unitCellWidth + spacing)
                let y = Double(slot.row) * (unitCellHeight + spacing)
                let width = Double(w) * unitCellWidth + Double(w - 1) * spacing
                let height = Double(h) * unitCellHeight + Double(h - 1) * spacing
                placed.append(
                    ControlCenterPlacedTile(
                        placement: placement,
                        column: slot.col,
                        row: slot.row,
                        columnSpan: w,
                        rowSpan: h,
                        rect: ControlCenterGridRect(x: x, y: y, width: width, height: height)
                    )
                )
            }
        }

        let usedRows = placed.map { $0.row + $0.rowSpan }.max() ?? 0
        let totalHeight = usedRows == 0
            ? 0
            : Double(usedRows) * unitCellHeight + Double(max(0, usedRows - 1)) * spacing

        return ControlCenterGridSolution(
            tiles: placed,
            rowCount: usedRows,
            contentWidth: gridContentWidth,
            contentHeight: totalHeight
        )
    }

    /// Exact point dimensions for a given tile footprint in the 4-column grid.
    public static func pixelSize(for size: ControlCenterTileSize) -> (width: Double, height: Double) {
        let w = min(columns, max(1, size.columnSpan))
        let h = max(1, size.rowSpan)
        return (
            width: Double(w) * unitCellWidth + Double(w - 1) * spacing,
            height: Double(h) * unitCellHeight + Double(h - 1) * spacing
        )
    }

    /// Maps a live corner-stretch footprint `(width, height)` to the closest supported `ControlCenterTileSize`
    /// with gentle hysteresis around `currentSize` so boundary hovers never flicker.
    public static func nearestSupportedSize(
        forWidth width: Double,
        height: Double,
        currentSize: ControlCenterTileSize,
        supported: [ControlCenterTileSize]
    ) -> ControlCenterTileSize {
        guard !supported.isEmpty else { return currentSize }
        let unitW = unitCellWidth + spacing
        let unitH = unitCellHeight + spacing
        var bestSize = currentSize
        var bestScore = Double.infinity

        for candidate in supported {
            let dim = pixelSize(for: candidate)
            let dx = (width - dim.width) / unitW
            let dy = (height - dim.height) / unitH
            let rawDistance = (dx * dx + dy * dy).squareRoot()
            let score = candidate == currentSize ? max(0, rawDistance - 0.14) : rawDistance
            if score < bestScore {
                bestScore = score
                bestSize = candidate
            }
        }
        return bestSize
    }

    /// Single atomic reorder operation produced by `targetReorderAction` (choosing between direct swap
    /// and list insertion so 2D multi-row cards like `2×2` Media stay anchored while stacked `2×1` pills swap cleanly).
    public enum ReorderAction: Sendable, Equatable {
        case swap(withIndex: Int)
        case move(toIndex: Int)
    }

    /// Applies a `ReorderAction` for `controlID` onto `placements` and returns the updated array.
    public static func applying(
        _ action: ReorderAction,
        for controlID: String,
        to placements: [ControlCenterPlacementConfig]
    ) -> [ControlCenterPlacementConfig] {
        guard let currentIndex = placements.firstIndex(where: { $0.controlID == controlID }) else {
            return placements
        }
        var updated = placements
        switch action {
        case .swap(let targetIndex):
            guard updated.indices.contains(targetIndex), targetIndex != currentIndex else { return placements }
            updated.swapAt(currentIndex, targetIndex)
        case .move(let targetIndex):
            guard updated.indices.contains(targetIndex), targetIndex != currentIndex else { return placements }
            let moved = updated.remove(at: currentIndex)
            updated.insert(moved, at: targetIndex)
        }
        return updated
    }

    /// Resolves the best non-oscillating reorder action (testing both direct swap and insertion) for `draggedControlID`
    /// as its drag center moves to `(pointX, pointY)`. Uses a strict center-distance energy decrease (`>= 10 pt` margin)
    /// across simulated packed layouts so mixed-size tiles (`1×1`, `2×1`, `2×2`, `4×1`, `4×2`) never bounce back.
    public static func targetReorderAction(
        for draggedControlID: String,
        pointX: Double,
        pointY: Double,
        placements: [ControlCenterPlacementConfig]
    ) -> ReorderAction? {
        guard let currentIndex = placements.firstIndex(where: { $0.controlID == draggedControlID }),
              placements.count > 1 else {
            return nil
        }
        let currentSolution = solve(placements: placements)
        guard let currentTile = currentSolution.tiles.first(where: { $0.placement.controlID == draggedControlID }) else {
            return nil
        }

        func centerDistance(_ rect: ControlCenterGridRect) -> Double {
            let cx = rect.x + rect.width * 0.5
            let cy = rect.y + rect.height * 0.5
            return hypot(pointX - cx, pointY - cy)
        }

        let currentDistance = centerDistance(currentTile.rect)
        let stayThreshold = min(currentTile.rect.width, currentTile.rect.height) * 0.34
        if currentDistance <= stayThreshold {
            return nil
        }

        var bestAction: ReorderAction?
        var bestDistance = currentDistance - 10.0

        for candidateIndex in placements.indices where candidateIndex != currentIndex {
            // Prefer direct swap on ties when tiles share a column beside a multi-row card (minimal collateral shift).
            for candidateAction in [ReorderAction.swap(withIndex: candidateIndex), ReorderAction.move(toIndex: candidateIndex)] {
                let simulated = applying(candidateAction, for: draggedControlID, to: placements)
                let candidateSolution = solve(placements: simulated)
                guard let candidateTile = candidateSolution.tiles.first(where: { $0.placement.controlID == draggedControlID }) else {
                    continue
                }
                let dist = centerDistance(candidateTile.rect)
                if dist + 0.5 < bestDistance {
                    bestDistance = dist
                    bestAction = candidateAction
                }
            }
        }
        return bestAction
    }
}
