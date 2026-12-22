import Foundation

/// Standardized modular Bento grid footprint for plugin widgets hosted on Weave Island (`ADR-025`).
public enum IslandWidgetSize: String, Codable, CaseIterable, Sendable, Equatable, Identifiable {
    /// Compact 1-column × 1-row tile (~148×96 pt): weather, next meeting, countdown.
    case small1x1
    /// Wide 2-column × 1-row strip (~308×96 pt): media controls, quick flows, concise note strip.
    case wide2x1
    /// Tall 1-column × 2-row column (~156×200 pt): agenda column, quick checklist.
    case tall1x2
    /// Full 2-column × 2-row studio card (~316×200 pt): mini note editor, calendar overview.
    case canvas2x2

    public var id: String { rawValue }

    /// Logical column span in the Island Bento grid (`1` or `2`).
    public var columnSpan: Int {
        switch self {
        case .small1x1, .tall1x2: 1
        case .wide2x1, .canvas2x2: 2
        }
    }

    /// Logical row span in the Island Bento grid (`1` or `2`).
    public var rowSpan: Int {
        switch self {
        case .small1x1, .wide2x1: 1
        case .tall1x2, .canvas2x2: 2
        }
    }

    /// Logical cell area (`columnSpan * rowSpan`) inside the `4 × 2` horizontal Hub grid (`max = 8 cells`).
    public var cellArea: Int {
        columnSpan * rowSpan
    }

    /// Preferred intrinsic height in points when placed inside the iPhone-proportioned Hub Bento grid.
    public var preferredGridHeight: Double {
        switch self {
        case .small1x1, .wide2x1: IslandBentoGridSolver.unitCellHeight
        case .tall1x2, .canvas2x2: IslandBentoGridSolver.unitCellHeight * 2 + IslandBentoGridSolver.rowSpacing
        }
    }

    /// Minimum comfortable width in points for crisp iPhone-scale legibility.
    public var minGridWidth: Double {
        switch self {
        case .small1x1, .tall1x2: IslandBentoGridSolver.unitCellWidth
        case .wide2x1, .canvas2x2: IslandBentoGridSolver.unitCellWidth * 2 + IslandBentoGridSolver.columnSpacing
        }
    }

    /// Compact grid-dimension badge (`1×1`, `2×1`, `1×2`, `2×2`) for the below-Island widget gallery and edit controls.
    public var shortGridLabel: String {
        switch self {
        case .small1x1: "1×1"
        case .wide2x1: "2×1"
        case .tall1x2: "1×2"
        case .canvas2x2: "2×2"
        }
    }

    /// Preserves all four interactive Bento sizes (`1×1`, `2×1`, `1×2`, `2×2`) while retaining API compatibility.
    public var normalizedInteractiveSize: IslandWidgetSize {
        self
    }
}

/// Distinguishes live Bento rendering from below-Island gallery thumbnail preview rendering
/// (Apple WidgetKit placeholder/snapshot parity without introducing background polling).
public enum IslandWidgetRenderMode: String, Codable, Sendable, Equatable {
    /// Real-time live content rendered inside the active Island Bento deck or dedicated compartment.
    case live
    /// Representative family preview rendered in the below-Island widget gallery while editing.
    case preview
}

/// Optional per-family metadata declared by a plugin for Apple WidgetKit-style size differentiation.
public struct IslandWidgetFamilySpec: Codable, Sendable, Equatable {
    public let summaryKey: String?
    public let supportsPreview: Bool

    public init(summaryKey: String? = nil, supportsPreview: Bool = true) {
        self.summaryKey = summaryKey
        self.supportsPreview = supportsPreview
    }

    enum CodingKeys: String, CodingKey {
        case summaryKey
        case supportsPreview
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.summaryKey = try c.decodeIfPresent(String.self, forKey: .summaryKey)
        self.supportsPreview = try c.decodeIfPresent(Bool.self, forKey: .supportsPreview) ?? true
    }
}

/// Declares which Island surfaces a plugin widget supports (`ADR-025` dual-form architecture).
public enum IslandWidgetPlacement: String, Codable, CaseIterable, Sendable, Equatable {
    /// Inline Bento card inside the Hub compartment.
    case hubGrid
    /// Dedicated top-wing compartment icon bead with its own elastic canvas.
    case dedicatedCompartment
    /// Supports both inline Hub Bento card and dedicated top-wing compartment simultaneously or independently.
    case both

    public var allowsHubGrid: Bool {
        self == .hubGrid || self == .both
    }

    public var allowsDedicatedCompartment: Bool {
        self == .dedicatedCompartment || self == .both
    }
}

/// Static descriptor contributed by any built-in or external plugin wishing to appear on Weave Island (`ADR-025`).
public struct IslandWidgetDescriptor: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let pluginID: String
    public let displayNameKey: String
    public let iconName: String
    public let supportedSizes: [IslandWidgetSize]
    public let defaultSize: IslandWidgetSize
    public let placement: IslandWidgetPlacement
    public let supportsDormantLiveWing: Bool
    public let preferredCompartmentWidth: Double
    public let preferredCompartmentHeight: Double
    public let order: Int
    public let familySpecs: [IslandWidgetSize: IslandWidgetFamilySpec]

    /// Interactive Bento sizes exposed in the below-Island gallery and resize cycle (`1×1`, `2×1`, `1×2`, `2×2`).
    public var interactiveSupportedSizes: [IslandWidgetSize] {
        supportedSizes.isEmpty ? [defaultSize] : supportedSizes
    }

    public init(
        id: String,
        pluginID: String,
        displayNameKey: String,
        iconName: String = "plugins",
        supportedSizes: [IslandWidgetSize] = [.wide2x1, .small1x1],
        defaultSize: IslandWidgetSize = .wide2x1,
        placement: IslandWidgetPlacement = .both,
        supportsDormantLiveWing: Bool = false,
        preferredCompartmentWidth: Double = 468,
        preferredCompartmentHeight: Double = 208,
        order: Int = 50,
        familySpecs: [IslandWidgetSize: IslandWidgetFamilySpec] = [:]
    ) {
        self.id = id
        self.pluginID = pluginID
        self.displayNameKey = displayNameKey
        self.iconName = iconName
        let validSizes = supportedSizes.isEmpty ? [defaultSize] : supportedSizes
        self.supportedSizes = validSizes
        self.defaultSize = validSizes.contains(defaultSize) ? defaultSize : validSizes[0]
        self.placement = placement
        self.supportsDormantLiveWing = supportsDormantLiveWing
        self.preferredCompartmentWidth = min(696, max(380, preferredCompartmentWidth))
        self.preferredCompartmentHeight = min(380, max(124, preferredCompartmentHeight))
        self.order = order
        var filteredSpecs: [IslandWidgetSize: IslandWidgetFamilySpec] = [:]
        for size in validSizes {
            if let spec = familySpecs[size] {
                filteredSpecs[size] = spec
            }
        }
        self.familySpecs = filteredSpecs
    }

    public func familySpec(for size: IslandWidgetSize) -> IslandWidgetFamilySpec? {
        familySpecs[size]
    }

    enum CodingKeys: String, CodingKey {
        case id, pluginID, displayNameKey, iconName, supportedSizes, defaultSize
        case placement, supportsDormantLiveWing, preferredCompartmentWidth, preferredCompartmentHeight, order
        case familySpecs
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let id = try c.decode(String.self, forKey: .id)
        let pluginID = try c.decodeIfPresent(String.self, forKey: .pluginID) ?? ""
        let displayNameKey = try c.decode(String.self, forKey: .displayNameKey)
        let iconName = try c.decodeIfPresent(String.self, forKey: .iconName) ?? "plugins"
        let supportedSizes = try c.decodeIfPresent([IslandWidgetSize].self, forKey: .supportedSizes) ?? [.wide2x1, .small1x1]
        let defaultSize = try c.decodeIfPresent(IslandWidgetSize.self, forKey: .defaultSize) ?? .wide2x1
        let placement = try c.decodeIfPresent(IslandWidgetPlacement.self, forKey: .placement) ?? .both
        let supportsDormantLiveWing = try c.decodeIfPresent(Bool.self, forKey: .supportsDormantLiveWing) ?? false
        let width = try c.decodeIfPresent(Double.self, forKey: .preferredCompartmentWidth) ?? 468
        let height = try c.decodeIfPresent(Double.self, forKey: .preferredCompartmentHeight) ?? 208
        let order = try c.decodeIfPresent(Int.self, forKey: .order) ?? 50
        let rawFamilySpecs = try c.decodeIfPresent([String: IslandWidgetFamilySpec].self, forKey: .familySpecs) ?? [:]
        var decodedSpecs: [IslandWidgetSize: IslandWidgetFamilySpec] = [:]
        for (rawKey, spec) in rawFamilySpecs {
            if let size = IslandWidgetSize(rawValue: rawKey) {
                decodedSpecs[size] = spec
            }
        }
        self.init(
            id: id,
            pluginID: pluginID,
            displayNameKey: displayNameKey,
            iconName: iconName,
            supportedSizes: supportedSizes,
            defaultSize: defaultSize,
            placement: placement,
            supportsDormantLiveWing: supportsDormantLiveWing,
            preferredCompartmentWidth: width,
            preferredCompartmentHeight: height,
            order: order,
            familySpecs: decodedSpecs
        )
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(pluginID, forKey: .pluginID)
        try c.encode(displayNameKey, forKey: .displayNameKey)
        try c.encode(iconName, forKey: .iconName)
        try c.encode(supportedSizes, forKey: .supportedSizes)
        try c.encode(defaultSize, forKey: .defaultSize)
        try c.encode(placement, forKey: .placement)
        try c.encode(supportsDormantLiveWing, forKey: .supportsDormantLiveWing)
        try c.encode(preferredCompartmentWidth, forKey: .preferredCompartmentWidth)
        try c.encode(preferredCompartmentHeight, forKey: .preferredCompartmentHeight)
        try c.encode(order, forKey: .order)
        if !familySpecs.isEmpty {
            let encodedSpecs = Dictionary(uniqueKeysWithValues: familySpecs.map { ($0.key.rawValue, $0.value) })
            try c.encode(encodedSpecs, forKey: .familySpecs)
        }
    }

    /// Re-stamps `pluginID` and blocks reserved `builtin.` widget IDs for untrusted external `.weaveplugin` bundles.
    public func sanitizedForExternalPlugin(ownerPluginID: String) -> IslandWidgetDescriptor? {
        let trimmedID = id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedID.isEmpty, !trimmedID.hasPrefix("builtin.") else { return nil }
        return IslandWidgetDescriptor(
            id: trimmedID,
            pluginID: ownerPluginID,
            displayNameKey: displayNameKey,
            iconName: iconName,
            supportedSizes: supportedSizes,
            defaultSize: defaultSize,
            placement: placement,
            supportsDormantLiveWing: supportsDormantLiveWing,
            preferredCompartmentWidth: preferredCompartmentWidth,
            preferredCompartmentHeight: preferredCompartmentHeight,
            order: max(50, order),
            familySpecs: familySpecs
        )
    }
}

/// Optional live dormant wing / satellite orb status payload supplied by an Island widget plugin.
public struct IslandWidgetLiveWingSnapshot: Codable, Sendable, Equatable {
    public let widgetID: String
    public let iconName: String
    public let leftLabel: String?
    public let rightLabel: String?
    public let progress: Double?
    public let badgeCount: Int?
    public let priority: Int

    public init(
        widgetID: String,
        iconName: String,
        leftLabel: String? = nil,
        rightLabel: String? = nil,
        progress: Double? = nil,
        badgeCount: Int? = nil,
        priority: Int = 10
    ) {
        self.widgetID = widgetID
        self.iconName = iconName
        self.leftLabel = leftLabel
        self.rightLabel = rightLabel
        self.progress = progress.map { min(1.0, max(0.0, $0)) }
        self.badgeCount = badgeCount
        self.priority = priority
    }
}

/// Sculpted hardware silhouette kind for Bluetooth headsets displayed on Weave Island (`ADR-036`).
public enum JadeHeadsetSilhouetteKind: String, Codable, Sendable, Equatable, CaseIterable {
    case airPodsPro
    case airPodsStem
    case airPodsMax
    case beatsBuds
    case genericOverEar
    case genericEarbuds
}

/// Active Noise Cancellation / listening mode reported by Apple AirPods & Beats (`ADR-036`).
public enum JadeHeadsetListeningMode: Int, Codable, Sendable, Equatable, CaseIterable {
    case off = 1
    case anc = 2
    case transparency = 3
    case adaptive = 4
}

/// Rich AirPods / Beats / Bluetooth headset battery & charging card payload rendered below the notch (`ADR-036`).
public struct IslandTransientPulseHeadsetCard: Codable, Sendable, Equatable {
    public let deviceName: String
    public let modelName: String
    public let silhouette: JadeHeadsetSilhouetteKind
    public let address: String?
    public let singlePercent: Int?
    public let leftPercent: Int?
    public let rightPercent: Int?
    public let casePercent: Int?
    public let isSingleCharging: Bool
    public let isLeftCharging: Bool
    public let isRightCharging: Bool
    public let isCaseCharging: Bool
    public let isLeftInEar: Bool?
    public let isRightInEar: Bool?
    public let supportsANC: Bool
    public let listeningMode: JadeHeadsetListeningMode?
    public let isProximityLidOpen: Bool

    public init(
        deviceName: String,
        modelName: String,
        silhouette: JadeHeadsetSilhouetteKind = .genericEarbuds,
        address: String? = nil,
        singlePercent: Int? = nil,
        leftPercent: Int? = nil,
        rightPercent: Int? = nil,
        casePercent: Int? = nil,
        isSingleCharging: Bool = false,
        isLeftCharging: Bool = false,
        isRightCharging: Bool = false,
        isCaseCharging: Bool = false,
        isLeftInEar: Bool? = nil,
        isRightInEar: Bool? = nil,
        supportsANC: Bool = false,
        listeningMode: JadeHeadsetListeningMode? = nil,
        isProximityLidOpen: Bool = false
    ) {
        self.deviceName = deviceName
        self.modelName = modelName
        self.silhouette = silhouette
        self.address = address
        self.singlePercent = singlePercent.map { min(100, max(0, $0)) }
        self.leftPercent = leftPercent.map { min(100, max(0, $0)) }
        self.rightPercent = rightPercent.map { min(100, max(0, $0)) }
        self.casePercent = casePercent.map { min(100, max(0, $0)) }
        self.isSingleCharging = isSingleCharging
        self.isLeftCharging = isLeftCharging
        self.isRightCharging = isRightCharging
        self.isCaseCharging = isCaseCharging
        self.isLeftInEar = isLeftInEar
        self.isRightInEar = isRightInEar
        self.supportsANC = supportsANC
        self.listeningMode = listeningMode
        self.isProximityLidOpen = isProximityLidOpen
    }

    /// True when Left and Right earbuds should be displayed in separate `L` / `R` columns
    /// (battery divergence `>= 5%`, differing charging state, or single bud active).
    public var shouldSplitEarbuds: Bool {
        if let left = leftPercent, let right = rightPercent {
            return abs(left - right) >= 5 || isLeftCharging != isRightCharging
        }
        return (leftPercent != nil) != (rightPercent != nil)
    }

    /// Combined earbud percentage when Left & Right are displayed as a unified pair.
    public var combinedBudsPercent: Int? {
        if let left = leftPercent, let right = rightPercent {
            return min(left, right)
        }
        return leftPercent ?? rightPercent ?? singlePercent
    }

    public var combinedBudsCharging: Bool {
        if leftPercent != nil && rightPercent != nil {
            return isLeftCharging && isRightCharging
        }
        return isLeftCharging || isRightCharging || isSingleCharging
    }
}

/// Risk tier for an AI Coding Agent tool call shown on Weave Island (`ADR-038`).
public enum JadeAgentToolRiskLevel: String, Codable, Sendable, Equatable {
    case readOnly
    case edit
    case command
    case unknown
}

/// Rich Obsidian Gold AI Coding Agent approval / completion / error card rendered below the notch (`ADR-038`).
public struct IslandTransientPulseAgentCard: Codable, Sendable, Equatable {
    public let sessionID: String
    public let requestID: String?
    public let agentName: String
    public let projectName: String
    public let phase: JadeLivePulseAgentPhase
    public let riskLevel: JadeAgentToolRiskLevel
    public let toolName: String?
    public let detailPreview: String?
    public let durationLabel: String?
    public let canApproveInline: Bool
    public let terminalName: String?
    public let activeSessionCount: Int

    public init(
        sessionID: String,
        requestID: String? = nil,
        agentName: String,
        projectName: String,
        phase: JadeLivePulseAgentPhase,
        riskLevel: JadeAgentToolRiskLevel = .unknown,
        toolName: String? = nil,
        detailPreview: String? = nil,
        durationLabel: String? = nil,
        canApproveInline: Bool = false,
        terminalName: String? = nil,
        activeSessionCount: Int = 1
    ) {
        self.sessionID = sessionID
        self.requestID = requestID
        self.agentName = agentName
        self.projectName = projectName
        self.phase = phase
        self.riskLevel = riskLevel
        self.toolName = toolName
        self.detailPreview = detailPreview
        self.durationLabel = durationLabel
        self.canApproveInline = canApproveInline
        self.terminalName = terminalName
        self.activeSessionCount = max(1, activeSessionCount)
    }
}

/// Interactive one-click action button rendered inside an actionable transient Live Activity banner (`ADR-034`).
public struct IslandTransientPulseAction: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let title: String
    public let iconName: String
    public let actionID: String

    public init(
        id: String,
        title: String,
        iconName: String,
        actionID: String
    ) {
        self.id = id
        self.title = title
        self.iconName = iconName
        self.actionID = actionID
    }
}

/// Non-focus-stealing transient Live Activity pulse shown briefly on Weave Island wings (`ADR-034`).
/// Automatically collapses after `durationSeconds` (pausing while hovered) and redacts sensitive labels under Mist Shield.
public struct IslandTransientPulse: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let pluginID: String
    public let widgetID: String?
    public let iconName: String
    public let label: String
    public let value: String?
    public let progress: Double?
    public let tone: JadeDeclarativeTone
    public let durationSeconds: Double
    public let priority: Int
    public let isSensitive: Bool
    public let actions: [IslandTransientPulseAction]
    public let headsetCard: IslandTransientPulseHeadsetCard?
    public let agentCard: IslandTransientPulseAgentCard?

    public init(
        id: String,
        pluginID: String,
        widgetID: String? = nil,
        iconName: String,
        label: String,
        value: String? = nil,
        progress: Double? = nil,
        tone: JadeDeclarativeTone = .jade,
        durationSeconds: Double = 2.2,
        priority: Int = 20,
        isSensitive: Bool = false,
        actions: [IslandTransientPulseAction] = [],
        headsetCard: IslandTransientPulseHeadsetCard? = nil,
        agentCard: IslandTransientPulseAgentCard? = nil
    ) {
        self.id = id
        self.pluginID = pluginID
        self.widgetID = widgetID
        self.iconName = iconName
        self.label = label
        self.value = value
        self.progress = progress.map { min(1.0, max(0.0, $0)) }
        self.tone = tone
        let maxDuration: Double = (agentCard?.canApproveInline == true) ? 120.0 : 8.0
        self.durationSeconds = min(maxDuration, max(1.2, durationSeconds))
        self.priority = priority
        self.isSensitive = isSensitive
        self.actions = Array(actions.prefix(3))
        self.headsetCard = headsetCard
        self.agentCard = agentCard
    }

    enum CodingKeys: String, CodingKey {
        case id, pluginID, widgetID, iconName, label, value, progress, tone, durationSeconds, priority, isSensitive, actions, headsetCard, agentCard
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try c.decode(String.self, forKey: .id),
            pluginID: try c.decode(String.self, forKey: .pluginID),
            widgetID: try c.decodeIfPresent(String.self, forKey: .widgetID),
            iconName: try c.decode(String.self, forKey: .iconName),
            label: try c.decode(String.self, forKey: .label),
            value: try c.decodeIfPresent(String.self, forKey: .value),
            progress: try c.decodeIfPresent(Double.self, forKey: .progress),
            tone: try c.decodeIfPresent(JadeDeclarativeTone.self, forKey: .tone) ?? .jade,
            durationSeconds: try c.decodeIfPresent(Double.self, forKey: .durationSeconds) ?? 2.2,
            priority: try c.decodeIfPresent(Int.self, forKey: .priority) ?? 20,
            isSensitive: try c.decodeIfPresent(Bool.self, forKey: .isSensitive) ?? false,
            actions: try c.decodeIfPresent([IslandTransientPulseAction].self, forKey: .actions) ?? [],
            headsetCard: try c.decodeIfPresent(IslandTransientPulseHeadsetCard.self, forKey: .headsetCard),
            agentCard: try c.decodeIfPresent(IslandTransientPulseAgentCard.self, forKey: .agentCard)
        )
    }
}

/// User-persisted placement & sizing configuration for an Island plugin widget (`ADR-025`).
public struct IslandWidgetPlacementConfig: Codable, Sendable, Equatable, Identifiable {
    public var id: String { widgetID }
    public let widgetID: String
    public let pluginID: String
    public var enabled: Bool
    public var size: IslandWidgetSize
    public var showInHub: Bool
    public var showAsCompartment: Bool

    public init(
        widgetID: String,
        pluginID: String,
        enabled: Bool = false,
        size: IslandWidgetSize = .wide2x1,
        showInHub: Bool = true,
        showAsCompartment: Bool = false
    ) {
        self.widgetID = widgetID
        self.pluginID = pluginID
        self.enabled = enabled
        self.size = size
        self.showInHub = showInHub
        self.showAsCompartment = showAsCompartment
    }
}

/// Pure Foundation protocol allowing any built-in or external plugin to contribute inline Hub Bento widgets
/// and/or dedicated top-wing compartments to Weave Island without importing AppKit/SwiftUI (`BKD-01`, `ADR-025`).
public protocol IslandWidgetContributing: WeavePlugin {
    var islandWidgets: [IslandWidgetDescriptor] { get }
    func renderIslandWidget(
        widgetID: String,
        size: IslandWidgetSize,
        isCompartment: Bool,
        fieldValues: [String: PluginSettingValue]
    ) async -> JadeDeclarativeViewSnapshot
    /// Apple WidgetKit-inspired render hook carrying `IslandWidgetRenderMode` (`.live` vs `.preview`).
    /// Plugins may implement this overload to supply representative placeholder data for the below-Island widget gallery
    /// when permissions are not yet granted or live data is unavailable.
    func renderIslandWidget(
        widgetID: String,
        size: IslandWidgetSize,
        mode: IslandWidgetRenderMode,
        isCompartment: Bool,
        fieldValues: [String: PluginSettingValue]
    ) async -> JadeDeclarativeViewSnapshot
    func handleIslandWidgetAction(
        _ event: JadeDeclarativeActionEvent,
        widgetID: String,
        size: IslandWidgetSize,
        isCompartment: Bool
    ) async -> JadeDeclarativeViewSnapshot?
    /// Optional dormant live-wing / satellite pearl status payload (`ADR-025` Step 3).
    /// Must NEVER run background polling timers (`MOT-01..05`) or leak private data under Mist Shield.
    func islandLiveWingSnapshot(widgetID: String) async -> IslandWidgetLiveWingSnapshot?
}

public extension IslandWidgetContributing {
    func renderIslandWidget(
        widgetID: String,
        size: IslandWidgetSize,
        mode: IslandWidgetRenderMode,
        isCompartment: Bool,
        fieldValues: [String: PluginSettingValue]
    ) async -> JadeDeclarativeViewSnapshot {
        await renderIslandWidget(
            widgetID: widgetID,
            size: size,
            isCompartment: isCompartment,
            fieldValues: fieldValues
        )
    }

    func handleIslandWidgetAction(
        _ event: JadeDeclarativeActionEvent,
        widgetID: String,
        size: IslandWidgetSize,
        isCompartment: Bool
    ) async -> JadeDeclarativeViewSnapshot? {
        nil
    }

    func islandLiveWingSnapshot(widgetID: String) async -> IslandWidgetLiveWingSnapshot? {
        nil
    }
}

/// Lightweight kind filter bar for the pure Weave Desk Shelf compartment (`ADR-025`).
public enum IslandShelfKindFilter: String, Codable, CaseIterable, Sendable, Equatable, Identifiable {
    case all
    case image
    case document
    case link

    public var id: String { rawValue }

    public func matches(_ kind: AssetKind) -> Bool {
        switch self {
        case .all: true
        case .image: kind == .image
        case .document: kind == .file || kind == .text
        case .link: kind == .link
        }
    }
}

/// One placed widget with exact 2D cell coordinates inside the iPhone-style `4 × 2` horizontal Hub grid (`ADR-025`).
public struct IslandBentoPlacedWidget: Sendable, Equatable, Identifiable {
    public var id: String { placement.id }
    public let placement: IslandWidgetPlacementConfig
    /// Zero-based horizontal column origin (`0 ..< 4`).
    public let column: Int
    /// Zero-based vertical row origin (`0 ..< 2`).
    public let row: Int
    /// Horizontal span in grid columns (`1` or `2`).
    public let columnSpan: Int
    /// Vertical span in grid rows (`1` or `2`).
    public let rowSpan: Int

    public init(
        placement: IslandWidgetPlacementConfig,
        column: Int,
        row: Int,
        columnSpan: Int,
        rowSpan: Int
    ) {
        self.placement = placement
        self.column = column
        self.row = row
        self.columnSpan = columnSpan
        self.rowSpan = rowSpan
    }
}

/// Complete deterministic 2D horizontal Bento layout solution (`≤ 4 columns × ≤ 2 rows`, max 8 cells / 4 width-2 widgets).
public struct IslandBentoGridSolution: Sendable, Equatable {
    public let placements: [IslandBentoPlacedWidget]
    public let usedColumns: Int
    public let usedRows: Int
    public let columnBudget: Int
    public let occupiedCells: Int
    public let overflowWidgetIDs: [String]
    public let suggestedBodyWidth: Double
    public let gridHeight: Double
    /// Resolved isotropic `1 × 1` square cell edge length in points (`width == height`).
    public let unitCellSize: Double
    /// Resolved inter-cell gap in points (shared horizontally and vertically).
    public let cellSpacing: Double

    public static let empty = IslandBentoGridSolution(
        placements: [],
        usedColumns: 0,
        usedRows: 0,
        columnBudget: 2,
        occupiedCells: 0,
        overflowWidgetIDs: [],
        suggestedBodyWidth: 436,
        gridHeight: 0,
        unitCellSize: IslandBentoGridSolver.unitCellWidth,
        cellSpacing: IslandBentoGridSolver.columnSpacing
    )

    public init(
        placements: [IslandBentoPlacedWidget],
        usedColumns: Int,
        usedRows: Int,
        columnBudget: Int,
        occupiedCells: Int,
        overflowWidgetIDs: [String] = [],
        suggestedBodyWidth: Double,
        gridHeight: Double,
        unitCellSize: Double = IslandBentoGridSolver.unitCellWidth,
        cellSpacing: Double = IslandBentoGridSolver.columnSpacing
    ) {
        self.placements = placements
        self.usedColumns = usedColumns
        self.usedRows = usedRows
        self.columnBudget = columnBudget
        self.occupiedCells = occupiedCells
        self.overflowWidgetIDs = overflowWidgetIDs
        self.suggestedBodyWidth = suggestedBodyWidth
        self.gridHeight = gridHeight
        self.unitCellSize = unitCellSize
        self.cellSpacing = cellSpacing
    }

    public var isEmpty: Bool { placements.isEmpty }
}

/// Deterministic, zero-UI 2D horizontal bin-packing solver inspired by iPhone Home Screen / StandBy widgets (`ADR-025`).
/// Strict capacity: max height = `2` rows, max width = `4` columns (`8` cells total = up to `4` width-2 plugins side-by-side).
/// Every `1 × 1` cell is strictly 1:1 square (`unitCellWidth == unitCellHeight`) and scales isotropically with `IslandSizePreset`.
public enum IslandBentoGridSolver {
    public static let maxColumns: Int = 4
    public static let maxRows: Int = 2
    public static let maxCells: Int = maxColumns * maxRows
    public static let unitCellWidth: Double = 136
    public static let unitCellHeight: Double = 136
    public static let rowSpacing: Double = 12
    public static let columnSpacing: Double = 12
    public static let horizontalPadding: Double = 28

    /// Isotropic 1:1 square cell edge length and inter-cell gap for each `IslandSizePreset`.
    public static func cellMetrics(for sizePreset: IslandSizePreset) -> (cellSize: Double, spacing: Double) {
        switch sizePreset {
        case .compact: (124, 10)
        case .standard: (136, 12)
        case .spacious: (148, 12)
        }
    }

    public static func solve(
        widgets: [IslandWidgetPlacementConfig],
        maxCanvasWidth: Double = 696,
        sizePreset: IslandSizePreset = .standard,
        maxGridHeight: Double? = nil
    ) -> IslandBentoGridSolution {
        let active = widgets.filter { $0.enabled && $0.showInHub }
        guard !active.isEmpty else { return .empty }

        // 2 rows × 4 columns occupancy grid (`occupied[row][col]`).
        var occupied = Array(repeating: Array(repeating: false, count: maxColumns), count: maxRows)
        var placed: [IslandBentoPlacedWidget] = []
        var overflowIDs: [String] = []

        func canPlace(col: Int, row: Int, w: Int, h: Int) -> Bool {
            guard col >= 0, row >= 0, col + w <= maxColumns, row + h <= maxRows else { return false }
            for r in row..<(row + h) {
                for c in col..<(col + w) where occupied[r][c] {
                    return false
                }
            }
            return true
        }

        func markOccupied(col: Int, row: Int, w: Int, h: Int) {
            for r in row..<(row + h) {
                for c in col..<(col + w) {
                    occupied[r][c] = true
                }
            }
        }

        // Row-major horizontal-first placement: fills Row 0 left-to-right up to 4 columns before wrapping to Row 1.
        // Supports true 2D iPhone packing (e.g., 2×2 on cols 0..1 beside two stacked 2×1 on cols 2..3, or 4× 2×1 in 4×2).
        for widget in active {
            let w = min(maxColumns, max(1, widget.size.columnSpan))
            let h = min(maxRows, max(1, widget.size.rowSpan))
            var foundSlot: (col: Int, row: Int)?
            outer: for row in 0...(maxRows - h) {
                for col in 0...(maxColumns - w) {
                    if canPlace(col: col, row: row, w: w, h: h) {
                        foundSlot = (col, row)
                        break outer
                    }
                }
            }
            if let slot = foundSlot {
                markOccupied(col: slot.col, row: slot.row, w: w, h: h)
                placed.append(
                    IslandBentoPlacedWidget(
                        placement: widget,
                        column: slot.col,
                        row: slot.row,
                        columnSpan: w,
                        rowSpan: h
                    )
                )
            } else {
                overflowIDs.append(widget.widgetID)
            }
        }

        guard !placed.isEmpty else { return .empty }

        let usedColumns = placed.map { $0.column + $0.columnSpan }.max() ?? 0
        let usedRows = placed.map { $0.row + $0.rowSpan }.max() ?? 0
        let columnBudget = max(2, min(maxColumns, usedColumns))
        let occupiedCells = placed.reduce(0) { $0 + ($1.columnSpan * $1.rowSpan) }

        let metrics = cellMetrics(for: sizePreset)
        let spacing = metrics.spacing
        let effectiveMaxCanvasWidth = max(436, maxCanvasWidth)
        let maxCellFromWidth = floor(
            (effectiveMaxCanvasWidth - horizontalPadding - Double(columnBudget - 1) * spacing) / Double(columnBudget)
        )
        var effectiveCell = min(metrics.cellSize, maxCellFromWidth)
        if let maxGridHeight, usedRows > 0 {
            let maxCellFromHeight = floor(
                (max(100, maxGridHeight) - Double(max(0, usedRows - 1)) * spacing) / Double(usedRows)
            )
            effectiveCell = min(effectiveCell, maxCellFromHeight)
        }
        effectiveCell = max(92, effectiveCell)

        let gridHeight = Double(usedRows) * effectiveCell + Double(max(0, usedRows - 1)) * spacing
        let naturalWidth = horizontalPadding + Double(columnBudget) * effectiveCell + Double(columnBudget - 1) * spacing

        // Proportioned Bento widths scaling smoothly by horizontal column count while preserving strict 1:1 cells.
        let rawWidth: Double
        switch columnBudget {
        case ...2:
            rawWidth = max(488, naturalWidth)
        case 3:
            rawWidth = max(544, naturalWidth)
        default:
            rawWidth = naturalWidth
        }
        let clampedWidth = min(max(436, rawWidth), effectiveMaxCanvasWidth)

        return IslandBentoGridSolution(
            placements: placed,
            usedColumns: usedColumns,
            usedRows: usedRows,
            columnBudget: columnBudget,
            occupiedCells: occupiedCells,
            overflowWidgetIDs: overflowIDs,
            suggestedBodyWidth: clampedWidth,
            gridHeight: gridHeight,
            unitCellSize: effectiveCell,
            cellSpacing: spacing
        )
    }
}

// MARK: - V4.2 Obsidian-Gold Unified Bento Slot & Smart Stack Architecture (`ADR-030`)

/// Built-in Island system capability widget identifiers unified into the `4 × 2` Bento & Smart Stack stage (`ADR-030`).
public enum IslandSystemWidgetID: String, Codable, CaseIterable, Sendable, Equatable, Identifiable {
    /// Recent clipboard items with one-click copy + Flying Gold Bead feedback (`剪贴灵匣`).
    case clipboardVault = "builtin.system.clipboard"
    /// iOS 18 Control-Center-inspired `2 × 2` flat-wash capture & Mist Shield cluster (`瞬截控制簇`).
    case captureCluster = "builtin.system.captureCluster"
    /// Droppy-inspired mini file stack fan with drag-in/out & quick switch to Tray (`暂存叠扇`).
    case trayMini = "builtin.system.trayMini"
    /// Interactive `1 × 1` 10-state Black-Gold Wukong micro-stage (`灵猴化身`).
    case wukongStage = "builtin.system.wukongStage"

    public var id: String { rawValue }

    public var descriptor: IslandWidgetDescriptor {
        switch self {
        case .clipboardVault:
            return IslandWidgetDescriptor(
                id: rawValue,
                pluginID: "builtin.system",
                displayNameKey: "island.v4.widget.clipboard",
                iconName: "clipboard",
                supportedSizes: [.small1x1, .wide2x1, .canvas2x2],
                defaultSize: .wide2x1,
                placement: .hubGrid,
                order: 10
            )
        case .captureCluster:
            return IslandWidgetDescriptor(
                id: rawValue,
                pluginID: "builtin.system",
                displayNameKey: "island.v4.widget.captureCluster",
                iconName: "capture",
                supportedSizes: [.small1x1, .wide2x1, .canvas2x2],
                defaultSize: .small1x1,
                placement: .hubGrid,
                order: 15
            )
        case .trayMini:
            return IslandWidgetDescriptor(
                id: rawValue,
                pluginID: "builtin.system",
                displayNameKey: "island.v4.widget.trayMini",
                iconName: "desk",
                supportedSizes: [.small1x1, .wide2x1, .canvas2x2],
                defaultSize: .small1x1,
                placement: .hubGrid,
                order: 20
            )
        case .wukongStage:
            return IslandWidgetDescriptor(
                id: rawValue,
                pluginID: "builtin.system",
                displayNameKey: "island.v4.widget.wukongStage",
                iconName: "weaveIsland",
                supportedSizes: [.small1x1, .wide2x1],
                defaultSize: .small1x1,
                placement: .hubGrid,
                order: 25
            )
        }
    }

    public static var allDescriptors: [IslandWidgetDescriptor] {
        allCases.map(\.descriptor)
    }
}

/// Persisted Bento slot capable of holding `1...3` stacked widgets (iPhone Smart Stack) at `1×1`, `2×1`, or `2×2` (`ADR-030`).
public struct IslandBentoSlotConfig: Codable, Sendable, Equatable, Identifiable {
    public static let maxStackDepth: Int = 3

    public var id: String
    public var size: IslandWidgetSize
    public var stackWidgetIDs: [String]
    public var activeStackIndex: Int

    public init(
        id: String,
        size: IslandWidgetSize = .small1x1,
        stackWidgetIDs: [String],
        activeStackIndex: Int = 0
    ) {
        self.id = id
        self.size = size
        let cleanIDs = Self.deduplicatedNonEmpty(stackWidgetIDs)
        self.stackWidgetIDs = Array(cleanIDs.prefix(Self.maxStackDepth))
        if self.stackWidgetIDs.isEmpty {
            self.activeStackIndex = 0
        } else {
            self.activeStackIndex = min(max(0, activeStackIndex), self.stackWidgetIDs.count - 1)
        }
    }

    public var isSmartStack: Bool {
        stackWidgetIDs.count > 1
    }

    public var activeWidgetID: String? {
        guard !stackWidgetIDs.isEmpty else { return nil }
        let idx = min(max(0, activeStackIndex), stackWidgetIDs.count - 1)
        return stackWidgetIDs[idx]
    }

    public func sanitized() -> IslandBentoSlotConfig? {
        let trimmedSlotID = id.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanStack = Array(Self.deduplicatedNonEmpty(stackWidgetIDs).prefix(Self.maxStackDepth))
        guard !cleanStack.isEmpty else { return nil }
        let fallbackID = trimmedSlotID.isEmpty ? "slot.\(cleanStack[0])" : trimmedSlotID
        let clampedIndex = min(max(0, activeStackIndex), cleanStack.count - 1)
        return IslandBentoSlotConfig(
            id: fallbackID,
            size: size,
            stackWidgetIDs: cleanStack,
            activeStackIndex: clampedIndex
        )
    }

    private static func deduplicatedNonEmpty(_ raw: [String]) -> [String] {
        var seen: Set<String> = []
        var result: [String] = []
        for item in raw {
            let trimmed = item.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty && seen.insert(trimmed).inserted {
                result.append(trimmed)
            }
        }
        return result
    }

    /// Out-of-the-box `4 × 2` Obsidian-Gold Bento layout (`4 + 2 + 1 + 1 = 8` cells, zero holes):
    /// Left `2×2` Media (`清音`), Top-Right `2×1` Calendar (`月令`), Bottom-Right `1×1` Wukong (`灵猴化身`) + `1×1` QuickNote (`玉笺`).
    public static let defaultBlackGoldLayout: [IslandBentoSlotConfig] = [
        IslandBentoSlotConfig(
            id: "slot.media",
            size: .canvas2x2,
            stackWidgetIDs: ["builtin.media.nowPlaying"]
        ),
        IslandBentoSlotConfig(
            id: "slot.calendar",
            size: .wide2x1,
            stackWidgetIDs: ["builtin.calendar.agenda"]
        ),
        IslandBentoSlotConfig(
            id: "slot.wukong",
            size: .small1x1,
            stackWidgetIDs: [IslandSystemWidgetID.wukongStage.rawValue]
        ),
        IslandBentoSlotConfig(
            id: "slot.focus",
            size: .small1x1,
            stackWidgetIDs: ["builtin.quicknote.scratchpad"]
        )
    ]
}

/// Resolved 2D placement for one Bento Smart-Stack slot inside the `4 × 2` Obsidian-Gold stage.
public struct IslandBentoPlacedSlot: Sendable, Equatable, Identifiable {
    public var id: String { slot.id }
    public let slot: IslandBentoSlotConfig
    public let activeWidgetID: String
    public let column: Int
    public let row: Int
    public let columnSpan: Int
    public let rowSpan: Int

    public init(
        slot: IslandBentoSlotConfig,
        activeWidgetID: String,
        column: Int,
        row: Int,
        columnSpan: Int,
        rowSpan: Int
    ) {
        self.slot = slot
        self.activeWidgetID = activeWidgetID
        self.column = column
        self.row = row
        self.columnSpan = columnSpan
        self.rowSpan = rowSpan
    }
}

/// Complete resolved `4 × 2` Bento deck layout combining slot metadata with `IslandBentoGridSolution` metrics.
public struct IslandBentoDeckSolution: Sendable, Equatable {
    public let placedSlots: [IslandBentoPlacedSlot]
    public let gridSolution: IslandBentoGridSolution
    public let overflowSlotIDs: [String]

    public static let empty = IslandBentoDeckSolution(
        placedSlots: [],
        gridSolution: .empty,
        overflowSlotIDs: []
    )

    public var isEmpty: Bool { placedSlots.isEmpty }
    public var occupiedCells: Int { gridSolution.occupiedCells }
}

/// Pure, zero-UI reducer for Bento slot packing, drag reordering, Smart Stack merging, flipping, and resizing (`ADR-030`).
public enum IslandBentoDeckReducer {
    public static let interactiveCycleSizes: [IslandWidgetSize] = [.small1x1, .wide2x1, .tall1x2, .canvas2x2]

    public static func sanitizeDeck(_ slots: [IslandBentoSlotConfig]) -> [IslandBentoSlotConfig] {
        var usedSlotIDs: Set<String> = []
        var usedWidgetIDs: Set<String> = []
        var clean: [IslandBentoSlotConfig] = []

        for rawSlot in slots {
            let uniqueWidgets = rawSlot.stackWidgetIDs.filter { rawID in
                let trimmed = rawID.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return false }
                return usedWidgetIDs.insert(trimmed).inserted
            }
            guard !uniqueWidgets.isEmpty else { continue }
            var slotID = rawSlot.id.trimmingCharacters(in: .whitespacesAndNewlines)
            if slotID.isEmpty || !usedSlotIDs.insert(slotID).inserted {
                slotID = "slot.\(uniqueWidgets[0])"
                var suffix = 2
                while !usedSlotIDs.insert(slotID).inserted {
                    slotID = "slot.\(uniqueWidgets[0]).\(suffix)"
                    suffix += 1
                }
            }
            let capped = Array(uniqueWidgets.prefix(IslandBentoSlotConfig.maxStackDepth))
            let clampedIdx = min(max(0, rawSlot.activeStackIndex), capped.count - 1)
            clean.append(
                IslandBentoSlotConfig(
                    id: slotID,
                    size: rawSlot.size.normalizedInteractiveSize,
                    stackWidgetIDs: capped,
                    activeStackIndex: clampedIdx
                )
            )
        }
        return clean
    }

    public static func solve(
        slots: [IslandBentoSlotConfig],
        availableWidgetIDs: Set<String>? = nil,
        maxCanvasWidth: Double = 696,
        sizePreset: IslandSizePreset = .standard,
        maxGridHeight: Double? = nil
    ) -> IslandBentoDeckSolution {
        var normalizedSlots: [IslandBentoSlotConfig] = []
        for slot in sanitizeDeck(slots) {
            let filteredStack: [String]
            if let availableWidgetIDs {
                filteredStack = slot.stackWidgetIDs.filter { availableWidgetIDs.contains($0) }
            } else {
                filteredStack = slot.stackWidgetIDs
            }
            guard !filteredStack.isEmpty else { continue }
            let idx = min(max(0, slot.activeStackIndex), filteredStack.count - 1)
            normalizedSlots.append(
                IslandBentoSlotConfig(
                    id: slot.id,
                    size: slot.size,
                    stackWidgetIDs: filteredStack,
                    activeStackIndex: idx
                )
            )
        }

        guard !normalizedSlots.isEmpty else { return .empty }

        let syntheticPlacements: [IslandWidgetPlacementConfig] = normalizedSlots.map { slot in
            IslandWidgetPlacementConfig(
                widgetID: slot.id,
                pluginID: slot.activeWidgetID ?? "builtin.system",
                enabled: true,
                size: slot.size,
                showInHub: true,
                showAsCompartment: false
            )
        }
        let grid = IslandBentoGridSolver.solve(
            widgets: syntheticPlacements,
            maxCanvasWidth: maxCanvasWidth,
            sizePreset: sizePreset,
            maxGridHeight: maxGridHeight
        )
        let slotByID = Dictionary(uniqueKeysWithValues: normalizedSlots.map { ($0.id, $0) })

        var placedSlots: [IslandBentoPlacedSlot] = []
        for placed in grid.placements {
            guard let slot = slotByID[placed.placement.widgetID],
                  let activeID = slot.activeWidgetID else { continue }
            placedSlots.append(
                IslandBentoPlacedSlot(
                    slot: slot,
                    activeWidgetID: activeID,
                    column: placed.column,
                    row: placed.row,
                    columnSpan: placed.columnSpan,
                    rowSpan: placed.rowSpan
                )
            )
        }

        return IslandBentoDeckSolution(
            placedSlots: placedSlots,
            gridSolution: grid,
            overflowSlotIDs: grid.overflowWidgetIDs
        )
    }

    public static func reorder(
        slots: [IslandBentoSlotConfig],
        movingSlotID: String,
        targetSlotID: String,
        insertAfter: Bool
    ) -> [IslandBentoSlotConfig] {
        var next = sanitizeDeck(slots)
        guard movingSlotID != targetSlotID,
              let fromIndex = next.firstIndex(where: { $0.id == movingSlotID }),
              next.contains(where: { $0.id == targetSlotID }) else {
            return next
        }
        let moving = next.remove(at: fromIndex)
        guard let targetIndex = next.firstIndex(where: { $0.id == targetSlotID }) else {
            next.append(moving)
            return next
        }
        let destination = insertAfter ? min(next.count, targetIndex + 1) : targetIndex
        next.insert(moving, at: destination)
        return next
    }

    public static func mergeSmartStack(
        slots: [IslandBentoSlotConfig],
        sourceSlotID: String,
        targetSlotID: String,
        maxDepth: Int = IslandBentoSlotConfig.maxStackDepth
    ) -> [IslandBentoSlotConfig] {
        var next = sanitizeDeck(slots)
        guard sourceSlotID != targetSlotID,
              let sourceIdx = next.firstIndex(where: { $0.id == sourceSlotID }),
              let targetIdx = next.firstIndex(where: { $0.id == targetSlotID }) else {
            return next
        }
        let source = next[sourceIdx]
        var target = next[targetIdx]
        let capacity = max(1, maxDepth) - target.stackWidgetIDs.count
        guard capacity > 0 else { return next }

        let incoming = Array(source.stackWidgetIDs.prefix(capacity))
        let remainingInSource = Array(source.stackWidgetIDs.dropFirst(incoming.count))
        target.stackWidgetIDs.append(contentsOf: incoming)
        target.activeStackIndex = max(0, target.stackWidgetIDs.count - 1)
        next[targetIdx] = target

        if remainingInSource.isEmpty {
            next.remove(at: sourceIdx)
        } else {
            var updatedSource = source
            updatedSource.stackWidgetIDs = remainingInSource
            updatedSource.activeStackIndex = 0
            next[sourceIdx] = updatedSource
        }
        return next
    }

    public static func stepStack(
        slots: [IslandBentoSlotConfig],
        slotID: String,
        delta: Int
    ) -> [IslandBentoSlotConfig] {
        var next = sanitizeDeck(slots)
        guard delta != 0,
              let idx = next.firstIndex(where: { $0.id == slotID }),
              next[idx].stackWidgetIDs.count > 1 else {
            return next
        }
        let count = next[idx].stackWidgetIDs.count
        let step = delta > 0 ? 1 : -1
        let wrapped = (next[idx].activeStackIndex + step + count) % count
        next[idx].activeStackIndex = wrapped
        return next
    }

    public static func selectStackIndex(
        slots: [IslandBentoSlotConfig],
        slotID: String,
        index: Int
    ) -> [IslandBentoSlotConfig] {
        var next = sanitizeDeck(slots)
        guard let idx = next.firstIndex(where: { $0.id == slotID }),
              !next[idx].stackWidgetIDs.isEmpty else {
            return next
        }
        next[idx].activeStackIndex = min(max(0, index), next[idx].stackWidgetIDs.count - 1)
        return next
    }

    public static func cycleSize(
        slots: [IslandBentoSlotConfig],
        slotID: String,
        allowedSizes: [IslandWidgetSize] = interactiveCycleSizes
    ) -> [IslandBentoSlotConfig] {
        var next = sanitizeDeck(slots)
        guard let idx = next.firstIndex(where: { $0.id == slotID }) else { return next }
        let ring = allowedSizes.isEmpty ? interactiveCycleSizes : allowedSizes
        if let currentPos = ring.firstIndex(of: next[idx].size) {
            next[idx].size = ring[(currentPos + 1) % ring.count]
        } else {
            next[idx].size = ring[0]
        }
        return next
    }

    public static func removeActiveOrSlot(
        slots: [IslandBentoSlotConfig],
        slotID: String
    ) -> [IslandBentoSlotConfig] {
        var next = sanitizeDeck(slots)
        guard let idx = next.firstIndex(where: { $0.id == slotID }) else { return next }
        if next[idx].stackWidgetIDs.count > 1 {
            let removeAt = min(max(0, next[idx].activeStackIndex), next[idx].stackWidgetIDs.count - 1)
            next[idx].stackWidgetIDs.remove(at: removeAt)
            next[idx].activeStackIndex = min(max(0, removeAt - 1), next[idx].stackWidgetIDs.count - 1)
        } else {
            next.remove(at: idx)
        }
        return next
    }

    public static func mountWidget(
        slots: [IslandBentoSlotConfig],
        widgetID: String,
        preferredSize: IslandWidgetSize = .small1x1,
        updateExistingSize: Bool = false
    ) -> [IslandBentoSlotConfig] {
        let trimmed = widgetID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return sanitizeDeck(slots) }
        let normalizedSize = preferredSize.normalizedInteractiveSize
        var next = sanitizeDeck(slots)
        if let existingIdx = next.firstIndex(where: { $0.stackWidgetIDs.contains(trimmed) }) {
            if let stackPos = next[existingIdx].stackWidgetIDs.firstIndex(of: trimmed) {
                next[existingIdx].activeStackIndex = stackPos
            }
            if updateExistingSize {
                next[existingIdx].size = normalizedSize
            }
            return next
        }

        // First try appending directly as a fresh slot if it fits in the `4 × 2` grid without overflow.
        let candidateSlot = IslandBentoSlotConfig(
            id: "slot.\(trimmed)",
            size: normalizedSize,
            stackWidgetIDs: [trimmed]
        )
        let candidateDeck = next + [candidateSlot]
        let solved = solve(slots: candidateDeck)
        if solved.overflowSlotIDs.isEmpty {
            return sanitizeDeck(candidateDeck)
        }

        // If `4 × 2` cells are full, try stacking into a same-size slot with spare Smart Stack capacity (`< 3`).
        if let stackTargetIdx = next.lastIndex(where: {
            $0.size == normalizedSize && $0.stackWidgetIDs.count < IslandBentoSlotConfig.maxStackDepth
        }) {
            next[stackTargetIdx].stackWidgetIDs.append(trimmed)
            next[stackTargetIdx].activeStackIndex = next[stackTargetIdx].stackWidgetIDs.count - 1
            return sanitizeDeck(next)
        }
        if let anyStackIdx = next.lastIndex(where: { $0.stackWidgetIDs.count < IslandBentoSlotConfig.maxStackDepth }) {
            next[anyStackIdx].stackWidgetIDs.append(trimmed)
            next[anyStackIdx].activeStackIndex = next[anyStackIdx].stackWidgetIDs.count - 1
            return sanitizeDeck(next)
        }

        // Otherwise insert at front so it immediately becomes visible on the Bento stage.
        next.insert(candidateSlot, at: 0)
        return sanitizeDeck(next)
    }

    /// Mounts or repositions a gallery widget dropped directly onto the Bento deck at an optional target slot.
    public static func mountWidgetAtTarget(
        slots: [IslandBentoSlotConfig],
        widgetID: String,
        preferredSize: IslandWidgetSize,
        targetSlotID: String?,
        insertAfter: Bool = false,
        mergeIntoTargetSlot: Bool = false
    ) -> [IslandBentoSlotConfig] {
        let trimmed = widgetID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return sanitizeDeck(slots) }
        guard let targetSlotID else {
            return mountWidget(
                slots: slots,
                widgetID: trimmed,
                preferredSize: preferredSize,
                updateExistingSize: true
            )
        }

        var next = sanitizeDeck(slots)
        guard let targetIdx = next.firstIndex(where: { $0.id == targetSlotID }) else {
            return mountWidget(
                slots: next,
                widgetID: trimmed,
                preferredSize: preferredSize,
                updateExistingSize: true
            )
        }

        if mergeIntoTargetSlot {
            if let existingIdx = next.firstIndex(where: { $0.stackWidgetIDs.contains(trimmed) }) {
                if existingIdx == targetIdx {
                    if let pos = next[existingIdx].stackWidgetIDs.firstIndex(of: trimmed) {
                        next[existingIdx].activeStackIndex = pos
                    }
                    return next
                }
                if next[targetIdx].stackWidgetIDs.count < IslandBentoSlotConfig.maxStackDepth {
                    if let pos = next[existingIdx].stackWidgetIDs.firstIndex(of: trimmed) {
                        next[existingIdx].stackWidgetIDs.remove(at: pos)
                        if next[existingIdx].stackWidgetIDs.isEmpty {
                            next.remove(at: existingIdx)
                        } else {
                            next[existingIdx].activeStackIndex = min(
                                max(0, next[existingIdx].activeStackIndex),
                                next[existingIdx].stackWidgetIDs.count - 1
                            )
                        }
                    }
                    if let refreshedTargetIdx = next.firstIndex(where: { $0.id == targetSlotID }) {
                        next[refreshedTargetIdx].stackWidgetIDs.append(trimmed)
                        next[refreshedTargetIdx].activeStackIndex = next[refreshedTargetIdx].stackWidgetIDs.count - 1
                    }
                    return sanitizeDeck(next)
                }
            } else if next[targetIdx].stackWidgetIDs.count < IslandBentoSlotConfig.maxStackDepth {
                next[targetIdx].stackWidgetIDs.append(trimmed)
                next[targetIdx].activeStackIndex = next[targetIdx].stackWidgetIDs.count - 1
                return sanitizeDeck(next)
            }
        }

        let normalizedSize = preferredSize.normalizedInteractiveSize
        if let existingIdx = next.firstIndex(where: { $0.stackWidgetIDs.contains(trimmed) }) {
            if let pos = next[existingIdx].stackWidgetIDs.firstIndex(of: trimmed) {
                next[existingIdx].activeStackIndex = pos
            }
            next[existingIdx].size = normalizedSize
            let movingID = next[existingIdx].id
            if movingID != targetSlotID {
                next = reorder(
                    slots: next,
                    movingSlotID: movingID,
                    targetSlotID: targetSlotID,
                    insertAfter: insertAfter
                )
            }
            return sanitizeDeck(next)
        }

        let candidateSlot = IslandBentoSlotConfig(
            id: "slot.\(trimmed)",
            size: normalizedSize,
            stackWidgetIDs: [trimmed]
        )
        let insertionIndex = min(next.count, insertAfter ? targetIdx + 1 : targetIdx)
        var positionedDeck = next
        positionedDeck.insert(candidateSlot, at: insertionIndex)
        let solved = solve(slots: positionedDeck)
        if solved.overflowSlotIDs.isEmpty {
            return sanitizeDeck(positionedDeck)
        }

        return mountWidget(
            slots: next,
            widgetID: trimmed,
            preferredSize: preferredSize,
            updateExistingSize: true
        )
    }
}
