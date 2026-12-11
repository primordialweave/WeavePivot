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
        order: Int = 50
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
        self.preferredCompartmentWidth = min(580, max(380, preferredCompartmentWidth))
        self.preferredCompartmentHeight = min(252, max(124, preferredCompartmentHeight))
        self.order = order
    }

    enum CodingKeys: String, CodingKey {
        case id, pluginID, displayNameKey, iconName, supportedSizes, defaultSize
        case placement, supportsDormantLiveWing, preferredCompartmentWidth, preferredCompartmentHeight, order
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
            order: order
        )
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
            order: max(50, order)
        )
    }
}

/// Optional live dormant wing / satellite orb status payload supplied by an Island widget plugin.
public struct IslandWidgetLiveWingSnapshot: Codable, Sendable, Equatable {
    public let widgetID: String
    public let iconName: String
    public let leftLabel: String?
    public let rightLabel: String?
    public let badgeCount: Int?
    public let priority: Int

    public init(
        widgetID: String,
        iconName: String,
        leftLabel: String? = nil,
        rightLabel: String? = nil,
        badgeCount: Int? = nil,
        priority: Int = 10
    ) {
        self.widgetID = widgetID
        self.iconName = iconName
        self.leftLabel = leftLabel
        self.rightLabel = rightLabel
        self.badgeCount = badgeCount
        self.priority = priority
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

    public static let empty = IslandBentoGridSolution(
        placements: [],
        usedColumns: 0,
        usedRows: 0,
        columnBudget: 2,
        occupiedCells: 0,
        overflowWidgetIDs: [],
        suggestedBodyWidth: 436,
        gridHeight: 0
    )

    public init(
        placements: [IslandBentoPlacedWidget],
        usedColumns: Int,
        usedRows: Int,
        columnBudget: Int,
        occupiedCells: Int,
        overflowWidgetIDs: [String] = [],
        suggestedBodyWidth: Double,
        gridHeight: Double
    ) {
        self.placements = placements
        self.usedColumns = usedColumns
        self.usedRows = usedRows
        self.columnBudget = columnBudget
        self.occupiedCells = occupiedCells
        self.overflowWidgetIDs = overflowWidgetIDs
        self.suggestedBodyWidth = suggestedBodyWidth
        self.gridHeight = gridHeight
    }

    public var isEmpty: Bool { placements.isEmpty }
}

/// Deterministic, zero-UI 2D horizontal bin-packing solver inspired by iPhone Home Screen / StandBy widgets (`ADR-025`).
/// Strict capacity: max height = `2` rows, max width = `4` columns (`8` cells total = up to `4` width-2 plugins side-by-side).
public enum IslandBentoGridSolver {
    public static let maxColumns: Int = 4
    public static let maxRows: Int = 2
    public static let maxCells: Int = maxColumns * maxRows
    public static let unitCellWidth: Double = 148
    public static let unitCellHeight: Double = 100
    public static let rowSpacing: Double = 10
    public static let columnSpacing: Double = 10
    public static let horizontalPadding: Double = 28

    public static func solve(
        widgets: [IslandWidgetPlacementConfig],
        maxCanvasWidth: Double = 676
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
        let gridHeight = Double(usedRows) * unitCellHeight + Double(max(0, usedRows - 1)) * rowSpacing

        // Proportioned Bento widths scaling smoothly by horizontal column count (2 → 488, 3 → 544, 4 → 650).
        let rawWidth: Double
        switch columnBudget {
        case ...2:
            rawWidth = 488
        case 3:
            rawWidth = 544
        default:
            rawWidth = horizontalPadding + Double(columnBudget) * unitCellWidth + Double(columnBudget - 1) * columnSpacing
        }
        let clampedWidth = min(max(436, rawWidth), max(436, maxCanvasWidth))

        return IslandBentoGridSolution(
            placements: placed,
            usedColumns: usedColumns,
            usedRows: usedRows,
            columnBudget: columnBudget,
            occupiedCells: occupiedCells,
            overflowWidgetIDs: overflowIDs,
            suggestedBodyWidth: clampedWidth,
            gridHeight: gridHeight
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
                supportedSizes: [.wide2x1, .small1x1, .canvas2x2],
                defaultSize: .wide2x1,
                placement: .hubGrid,
                order: 10
            )
        case .captureCluster:
            return IslandWidgetDescriptor(
                id: rawValue,
                pluginID: "builtin.system",
                displayNameKey: "island.v4.widget.capture",
                iconName: "capture",
                supportedSizes: [.small1x1, .wide2x1],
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
                displayNameKey: "island.v4.widget.wukong",
                iconName: "weaveIsland",
                supportedSizes: [.small1x1],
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

    /// Out-of-the-box `4 × 2` Obsidian-Gold Bento layout (`2 + 1 + 1 + 2 + 1 + 1 = 8` cells, zero holes, 2 Smart Stacks).
    public static let defaultBlackGoldLayout: [IslandBentoSlotConfig] = [
        IslandBentoSlotConfig(
            id: "slot.media",
            size: .wide2x1,
            stackWidgetIDs: ["builtin.media.nowPlaying"]
        ),
        IslandBentoSlotConfig(
            id: "slot.focus",
            size: .small1x1,
            stackWidgetIDs: ["builtin.quicknote.scratchpad"]
        ),
        IslandBentoSlotConfig(
            id: "slot.wukong",
            size: .small1x1,
            stackWidgetIDs: [IslandSystemWidgetID.wukongStage.rawValue]
        ),
        IslandBentoSlotConfig(
            id: "slot.clipboardFlow",
            size: .wide2x1,
            stackWidgetIDs: [IslandSystemWidgetID.clipboardVault.rawValue, "builtin.flow.quickRuns"]
        ),
        IslandBentoSlotConfig(
            id: "slot.captureCalendar",
            size: .small1x1,
            stackWidgetIDs: [IslandSystemWidgetID.captureCluster.rawValue, "builtin.calendar.agenda"]
        ),
        IslandBentoSlotConfig(
            id: "slot.trayMini",
            size: .small1x1,
            stackWidgetIDs: [IslandSystemWidgetID.trayMini.rawValue]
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
    public static let interactiveCycleSizes: [IslandWidgetSize] = [.small1x1, .wide2x1, .canvas2x2]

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
                    size: rawSlot.size,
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
        maxCanvasWidth: Double = 676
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
        let grid = IslandBentoGridSolver.solve(widgets: syntheticPlacements, maxCanvasWidth: maxCanvasWidth)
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
        preferredSize: IslandWidgetSize = .small1x1
    ) -> [IslandBentoSlotConfig] {
        let trimmed = widgetID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return sanitizeDeck(slots) }
        var next = sanitizeDeck(slots)
        if let existingIdx = next.firstIndex(where: { $0.stackWidgetIDs.contains(trimmed) }) {
            if let stackPos = next[existingIdx].stackWidgetIDs.firstIndex(of: trimmed) {
                next[existingIdx].activeStackIndex = stackPos
            }
            return next
        }

        // First try appending directly as a fresh slot if it fits in the `4 × 2` grid without overflow.
        let candidateSlot = IslandBentoSlotConfig(
            id: "slot.\(trimmed)",
            size: preferredSize,
            stackWidgetIDs: [trimmed]
        )
        let candidateDeck = next + [candidateSlot]
        let solved = solve(slots: candidateDeck)
        if solved.overflowSlotIDs.isEmpty {
            return sanitizeDeck(candidateDeck)
        }

        // If `4 × 2` cells are full, try stacking into a same-size slot with spare Smart Stack capacity (`< 3`).
        if let stackTargetIdx = next.lastIndex(where: {
            $0.size == preferredSize && $0.stackWidgetIDs.count < IslandBentoSlotConfig.maxStackDepth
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
}
