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
    public static let unitCellWidth: Double = 132
    public static let unitCellHeight: Double = 84
    public static let rowSpacing: Double = 8
    public static let columnSpacing: Double = 8
    public static let horizontalPadding: Double = 24

    public static func solve(
        widgets: [IslandWidgetPlacementConfig],
        maxCanvasWidth: Double = 604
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

        // Compact iPhone-proportioned widths scaling smoothly by horizontal column count (2 → 436, 3 → 476, 4 → 576).
        let rawWidth: Double
        switch columnBudget {
        case ...2:
            rawWidth = 436
        case 3:
            rawWidth = 476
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
