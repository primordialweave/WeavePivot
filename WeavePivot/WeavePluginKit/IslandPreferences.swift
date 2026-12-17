import Foundation

/// Compartments inside expanded Weave Island (`WEAVE_ISLAND_SPEC` §3.5, `ADR-024`).
public enum IslandCompartment: String, Codable, CaseIterable, Sendable, Equatable, Identifiable {
    /// Quick command launchpad (customizable 3–5 action tiles + mini recent strip).
    case hub
    /// Horizontal recent staging shelf with rich previews & outbound drag-and-drop.
    case shelf
    /// Live background tasks & Paste Queue controls (auto-badged when active).
    case activity

    public var id: String { rawValue }
}

/// Three one-click aesthetic personas for Weave Island 2.0 (`ADR-024`).
/// All three strictly protect `#000000` across `0...safeAreaTop` on notched MacBooks (`ADR-015`).
public enum IslandSurfaceStyle: String, Codable, CaseIterable, Sendable, Equatable, Identifiable {
    /// Default: Native macOS 26 untinted Liquid Glass + translucent smoked obsidian-celadon depth & jade rim.
    case obsidianGlass
    /// Minimal stealth: Matte pure optical black hardware continuation with restrained hairline rim.
    case pureObsidian
    /// Eastern jade lustre: Native Liquid Glass + infused active JadeMaterial glaze, Fresnel rim & optional filigree.
    case celadonLustre

    public var id: String { rawValue }
}

/// Overall body scale preset for expanded & compact Weave Island (`ADR-024`).
public enum IslandSizePreset: String, Codable, CaseIterable, Sendable, Equatable, Identifiable {
    case compact
    case standard
    case spacious

    public var id: String { rawValue }

    /// Horizontal width multiplier applied to compact/expanded/result island widths.
    public var widthScale: Double {
        switch self {
        case .compact: 0.90
        case .standard: 1.00
        case .spacious: 1.12
        }
    }
}

/// Color source for the dormant GPU-composited rim shimmer (`ADR-021`, `ADR-024`).
public enum IslandRimPaletteMode: String, Codable, CaseIterable, Sendable, Equatable, Identifiable {
    /// Classical warm satin gold matching the Golden Weft cord.
    case goldenWeft
    /// Follows the user's currently selected 9-stone `JadeMaterial` accent.
    case followAccent

    public var id: String { rawValue }
}

/// Physics rhythm personality for Weave Island springs (`ADR-012`, `ADR-024`).
public enum IslandMotionStyle: String, Codable, CaseIterable, Sendable, Equatable, Identifiable {
    /// Organic buoyant two-axis fluid spring with critically-damped collapse (default).
    case fluidSpring
    /// Crisp low-bounce fast open & collapse.
    case snappy
    /// Calm gentle ink-bloom settle with softer bounce.
    case inkCalm
    /// Strictly mirrors the main window's `AppearancePreferences.motionRhythm`.
    case followSystem

    public var id: String { rawValue }
}

/// What happens after hovering over the dormant notch / detached capsule for `hoverDelayMilliseconds`.
public enum IslandHoverAction: String, Codable, CaseIterable, Sendable, Equatable, Identifiable {
    /// Unfurls Golden Weft (`金纬`) below the notch (default, preserves `CLP-13`).
    case revealWeft
    /// Gently wakes the slim Weave Island wing peek without opening Golden Weft.
    case peekIsland
    /// Anti-accidental-touch mode: plays a subtle rim shimmer only without expanding anything.
    case rimShimmerOnly

    public var id: String { rawValue }
}

/// What happens when single-clicking the dormant notch / detached capsule.
public enum IslandClickAction: String, Codable, CaseIterable, Sendable, Equatable, Identifiable {
    /// Opens the slim compact search bar (`一字玉簪`, default).
    case openCompact
    /// Expands directly to `defaultCompartment` in one click.
    case openExpanded

    public var id: String { rawValue }
}

/// Presentation style for non-intrusive collect / capture confirmations (`ADR-024`).
public enum IslandSneakPeekStyle: String, Codable, CaseIterable, Sendable, Equatable, Identifiable {
    /// Calm slim tag below the notch (hover upgrades to 3-action strip).
    case slimTag
    /// Zero downward drop on notched screens: subtle side-wing confirmation beside camera cutout.
    case inlineWings
    /// Silent dormant rim pulse only (no result expansion).
    case off

    public var id: String { rawValue }
}

/// Multi-monitor placement rule for Weave Island (`ADR-004`, `ADR-024`).
public enum IslandDisplayPolicy: String, Codable, CaseIterable, Sendable, Equatable, Identifiable {
    /// Follows the display under the active cursor while dormant (default).
    case followActivePointer
    /// Anchors strictly to the built-in notched display when available.
    case builtInNotchOnly
    /// Locks strictly to the primary display.
    case primaryDisplayOnly

    public var id: String { rawValue }
}

/// Dormant visual style on external / notchless displays (`ADR-004`, `ADR-024`).
public enum DetachedIslandStyle: String, Codable, CaseIterable, Sendable, Equatable, Identifiable {
    /// Floating pill beneath the menu bar (default).
    case floatingPill
    /// Auto-hides into a razor-thin 4 pt luminous jade thread under the menu bar until hovered/pulled.
    case autoHideThread
    /// Flush top-docked simulated notch silhouette anchored directly beneath the menu bar.
    case topDockedNotch

    public var id: String { rawValue }
}

/// Behavior while a frontmost macOS app occupies a native full-screen Space (`ADR-024`).
public enum IslandFullScreenPolicy: String, Codable, CaseIterable, Sendable, Equatable, Identifiable {
    /// Suppresses accidental hover triggers (e.g. while watching video) while keeping hotkeys active.
    case suppressHoverKeepHotkey
    /// Completely hides the island panel and rim while in full-screen apps (hotkeys still restore).
    case hideCompletely
    /// Keeps hover and ambient rim active over full-screen apps.
    case keepActive

    public var id: String { rawValue }
}

/// Customizable quick-action tiles rendered inside the expanded Island Hub compartment (`ADR-024`).
public enum IslandQuickActionID: String, Codable, CaseIterable, Sendable, Equatable, Identifiable {
    case clipboard
    case captureRegion
    case captureScroll
    case captureQuickRecord
    case pasteToDesk
    case openHub
    case toggleMist
    case openToolbox
    case pinnedFlow

    public var id: String { rawValue }
}

/// Curated one-click scenario bundles coordinating persona, motion, hover, and quick actions (`ADR-024`).
public enum IslandScenarioPreset: String, Codable, CaseIterable, Sendable, Equatable, Identifiable {
    /// Minimal stealth matte black, anti-accidental-touch rim-only hover, snappy collapse.
    case minimalFocus
    /// Balanced celadon lustre, fluid spring, Golden Weft hover, jade accent rim.
    case warmJade
    /// Spacious obsidian glass, one-click full expand, high-throughput capture & flow tiles.
    case powerCollector

    public var id: String { rawValue }

    public func apply(to preferences: inout IslandPreferences) {
        switch self {
        case .minimalFocus:
            preferences.surfaceStyle = .pureObsidian
            preferences.sizePreset = .compact
            preferences.rimStyle = .pulseOnEvent
            preferences.rimPalette = .followAccent
            preferences.motionStyle = .snappy
            preferences.hoverAction = .rimShimmerOnly
            preferences.hoverDelayMilliseconds = 280
            preferences.clickAction = .openCompact
            preferences.sneakPeekStyle = .inlineWings
            preferences.cursorSpecularEnabled = false
            preferences.showsDormantLiveWings = false
            preferences.quickActionIDs = [.clipboard, .captureRegion, .toggleMist]
            preferences.companionMode = .classic
            preferences.companionLiveliness = .serene
        case .warmJade:
            preferences.surfaceStyle = .celadonLustre
            preferences.sizePreset = .standard
            preferences.rimStyle = .ambientFlow
            preferences.rimPalette = .followAccent
            preferences.motionStyle = .fluidSpring
            preferences.hoverAction = .revealWeft
            preferences.hoverDelayMilliseconds = 160
            preferences.clickAction = .openCompact
            preferences.sneakPeekStyle = .slimTag
            preferences.cursorSpecularEnabled = true
            preferences.showsDormantLiveWings = true
            preferences.quickActionIDs = [.clipboard, .captureRegion, .pasteToDesk, .openHub]
            preferences.companionMode = .wukong
            preferences.companionLiveliness = .lively
        case .powerCollector:
            preferences.surfaceStyle = .obsidianGlass
            preferences.sizePreset = .spacious
            preferences.rimStyle = .pulseOnEvent
            preferences.rimPalette = .goldenWeft
            preferences.motionStyle = .fluidSpring
            preferences.hoverAction = .revealWeft
            preferences.hoverDelayMilliseconds = 100
            preferences.clickAction = .openExpanded
            preferences.sneakPeekStyle = .slimTag
            preferences.cursorSpecularEnabled = true
            preferences.showsDormantLiveWings = true
            preferences.quickActionIDs = [.clipboard, .captureRegion, .captureScroll, .pasteToDesk, .pinnedFlow]
            preferences.companionMode = .wukong
            preferences.companionLiveliness = .playful
        }
        preferences = preferences.sanitized()
    }
}

/// Diegetic companion & polymorphic Ruyi Staff mode for Weave Island (`ADR-029`).
public enum IslandCompanionMode: String, Codable, CaseIterable, Sendable, Equatable, Identifiable {
    /// Full Wukong companion silhouette, Fiery Golden Eyes, Somersault Cloud, Hair Clones, Ruyi Staff & Nine-Toothed Rake.
    case wukong
    /// Polymorphic golden Ruyi Staff, ferrules, and Nine-Toothed Rake collect without the monkey silhouette.
    case goldenZen
    /// Classic Weave Island 2.0 minimal obsidian-celadon presentation.
    case classic

    public var id: String { rawValue }

    /// Whether the conserved Ruyi Staff & Nine-Toothed Rake prop physics are active.
    public var usesRuyiStaffProps: Bool {
        self != .classic
    }

    /// Whether the procedural Wukong character rig (ears, fillet, spherical gaze, tail, clones) is visible.
    public var showsWukongCharacter: Bool {
        self == .wukong
    }
}

/// Responsiveness & wake-zone micro-idle cadence for the Wukong companion (`ADR-029`).
public enum IslandCompanionLiveliness: String, Codable, CaseIterable, Sendable, Equatable, Identifiable {
    /// Calm gaze follow only; suppresses autonomous wake-zone micro-idles.
    case serene
    /// Balanced gaze follow, wake-zone micro-idles, 3-poke escalation, and shake-to-dizzy.
    case lively
    /// Snappier micro-idle cadence and livelier Golden Weft & tail motion gain.
    case playful

    public var id: String { rawValue }

    public var motionGain: Double {
        switch self {
        case .serene: 0.72
        case .lively: 1.0
        case .playful: 1.24
        }
    }
}

/// Complete persisted personalization model for Weave Island 2.0 (`ADR-024`, pure Foundation / `BKD-01`).
public struct IslandPreferences: Codable, Sendable, Equatable {
    public static let allowedHoverDelayMilliseconds = [100, 160, 280]
    public static let minQuickActions = 3
    public static let maxQuickActions = 5
    public static let defaultQuickActions: [IslandQuickActionID] = [
        .clipboard, .captureRegion, .pasteToDesk, .openHub
    ]

    // 1. Visual persona & geometry
    public var surfaceStyle: IslandSurfaceStyle
    public var sizePreset: IslandSizePreset
    public var rimStyle: DormantGoldRimStyle
    public var rimPalette: IslandRimPaletteMode
    public var detachedStyle: DetachedIslandStyle
    public var detachedPosition: DetachedCapsulePosition

    // 2. Motion & tactile feedback
    public var motionStyle: IslandMotionStyle
    public var returnFlightEnabled: Bool
    public var jadeRippleEnabled: Bool
    public var cursorSpecularEnabled: Bool
    public var hapticsEnabled: Bool

    // 3. Triggers & interaction
    public var hoverAction: IslandHoverAction
    public var hoverDelayMilliseconds: Int
    public var clickAction: IslandClickAction
    public var verticalSwipeEnabled: Bool
    public var dragMagnetEnabled: Bool
    public var cursorShakePouchEnabled: Bool
    public var sneakPeekStyle: IslandSneakPeekStyle

    // 4. Multi-display, full-screen & privacy
    public var displayPolicy: IslandDisplayPolicy
    public var fullScreenPolicy: IslandFullScreenPolicy
    public var hideInScreenCaptureAndSharing: Bool

    // 5. Compartments, quick tiles & modular plugin widgets (`ADR-025`)
    public var defaultCompartment: IslandCompartment
    public var enabledCompartments: [IslandCompartment]
    public var quickActionIDs: [IslandQuickActionID]
    public var showsDormantLiveWings: Bool
    /// Whether the right-side Obsidian-Gold Monkey Hair Clone satellite orb (`猴毛分身`) may appear beside Weave Island.
    public var showsTrailingHairClone: Bool
    /// Ordered user placement configuration for plugin widgets hosted in Hub Bento grid and/or top-wing compartments.
    /// Defaults empty so Hub starts in its ultra-sleek compact quick-actions form until the user opts in.
    public var widgetPlacements: [IslandWidgetPlacementConfig]
    /// V4.2 unified Obsidian-Gold Bento & Smart Stack slot deck (`ADR-030`).
    /// Unifies built-in system capabilities and `IslandWidgetContributing` plugin widgets in one `4 × 2` stage.
    public var bentoSlots: [IslandBentoSlotConfig]

    // 6. Diegetic Wukong companion & Ruyi Staff mode (`ADR-029`, `ADR-030`)
    public var companionMode: IslandCompanionMode
    public var companionLiveliness: IslandCompanionLiveliness

    enum CodingKeys: String, CodingKey {
        case surfaceStyle
        case sizePreset
        case rimStyle
        case rimPalette
        case detachedStyle
        case detachedPosition
        case motionStyle
        case returnFlightEnabled
        case jadeRippleEnabled
        case cursorSpecularEnabled
        case hapticsEnabled
        case hoverAction
        case hoverDelayMilliseconds
        case clickAction
        case verticalSwipeEnabled
        case dragMagnetEnabled
        case cursorShakePouchEnabled
        case sneakPeekStyle
        case displayPolicy
        case fullScreenPolicy
        case hideInScreenCaptureAndSharing
        case defaultCompartment
        case enabledCompartments
        case quickActionIDs
        case showsDormantLiveWings
        case showsTrailingHairClone
        case widgetPlacements
        case bentoSlots
        case companionMode
        case companionLiveliness
    }

    public init(
        surfaceStyle: IslandSurfaceStyle = .obsidianGlass,
        sizePreset: IslandSizePreset = .standard,
        rimStyle: DormantGoldRimStyle = .pulseOnEvent,
        rimPalette: IslandRimPaletteMode = .goldenWeft,
        detachedStyle: DetachedIslandStyle = .floatingPill,
        detachedPosition: DetachedCapsulePosition = .center,
        motionStyle: IslandMotionStyle = .fluidSpring,
        returnFlightEnabled: Bool = true,
        jadeRippleEnabled: Bool = true,
        cursorSpecularEnabled: Bool = true,
        hapticsEnabled: Bool = true,
        hoverAction: IslandHoverAction = .revealWeft,
        hoverDelayMilliseconds: Int = 160,
        clickAction: IslandClickAction = .openCompact,
        verticalSwipeEnabled: Bool = true,
        dragMagnetEnabled: Bool = true,
        cursorShakePouchEnabled: Bool = true,
        sneakPeekStyle: IslandSneakPeekStyle = .slimTag,
        displayPolicy: IslandDisplayPolicy = .followActivePointer,
        fullScreenPolicy: IslandFullScreenPolicy = .suppressHoverKeepHotkey,
        hideInScreenCaptureAndSharing: Bool = false,
        defaultCompartment: IslandCompartment = .hub,
        enabledCompartments: [IslandCompartment] = IslandCompartment.allCases,
        quickActionIDs: [IslandQuickActionID] = IslandPreferences.defaultQuickActions,
        showsDormantLiveWings: Bool = true,
        showsTrailingHairClone: Bool = true,
        widgetPlacements: [IslandWidgetPlacementConfig] = [],
        bentoSlots: [IslandBentoSlotConfig] = IslandBentoSlotConfig.defaultBlackGoldLayout,
        companionMode: IslandCompanionMode = .wukong,
        companionLiveliness: IslandCompanionLiveliness = .lively
    ) {
        self.surfaceStyle = surfaceStyle
        self.sizePreset = sizePreset
        self.rimStyle = rimStyle
        self.rimPalette = rimPalette
        self.detachedStyle = detachedStyle
        self.detachedPosition = detachedPosition
        self.motionStyle = motionStyle
        self.returnFlightEnabled = returnFlightEnabled
        self.jadeRippleEnabled = jadeRippleEnabled
        self.cursorSpecularEnabled = cursorSpecularEnabled
        self.hapticsEnabled = hapticsEnabled
        self.hoverAction = hoverAction
        self.hoverDelayMilliseconds = hoverDelayMilliseconds
        self.clickAction = clickAction
        self.verticalSwipeEnabled = verticalSwipeEnabled
        self.dragMagnetEnabled = dragMagnetEnabled
        self.cursorShakePouchEnabled = cursorShakePouchEnabled
        self.sneakPeekStyle = sneakPeekStyle
        self.displayPolicy = displayPolicy
        self.fullScreenPolicy = fullScreenPolicy
        self.hideInScreenCaptureAndSharing = hideInScreenCaptureAndSharing
        self.defaultCompartment = defaultCompartment
        self.enabledCompartments = enabledCompartments
        self.quickActionIDs = quickActionIDs
        self.showsDormantLiveWings = showsDormantLiveWings
        self.showsTrailingHairClone = showsTrailingHairClone
        self.widgetPlacements = widgetPlacements
        self.bentoSlots = bentoSlots
        self.companionMode = companionMode
        self.companionLiveliness = companionLiveliness
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.surfaceStyle = try c.decodeIfPresent(IslandSurfaceStyle.self, forKey: .surfaceStyle) ?? .obsidianGlass
        self.sizePreset = try c.decodeIfPresent(IslandSizePreset.self, forKey: .sizePreset) ?? .standard
        self.rimStyle = try c.decodeIfPresent(DormantGoldRimStyle.self, forKey: .rimStyle) ?? .pulseOnEvent
        self.rimPalette = try c.decodeIfPresent(IslandRimPaletteMode.self, forKey: .rimPalette) ?? .goldenWeft
        self.detachedStyle = try c.decodeIfPresent(DetachedIslandStyle.self, forKey: .detachedStyle) ?? .floatingPill
        self.detachedPosition = try c.decodeIfPresent(DetachedCapsulePosition.self, forKey: .detachedPosition) ?? .center
        self.motionStyle = try c.decodeIfPresent(IslandMotionStyle.self, forKey: .motionStyle) ?? .fluidSpring
        self.returnFlightEnabled = try c.decodeIfPresent(Bool.self, forKey: .returnFlightEnabled) ?? true
        self.jadeRippleEnabled = try c.decodeIfPresent(Bool.self, forKey: .jadeRippleEnabled) ?? true
        self.cursorSpecularEnabled = try c.decodeIfPresent(Bool.self, forKey: .cursorSpecularEnabled) ?? true
        self.hapticsEnabled = try c.decodeIfPresent(Bool.self, forKey: .hapticsEnabled) ?? true
        self.hoverAction = try c.decodeIfPresent(IslandHoverAction.self, forKey: .hoverAction) ?? .revealWeft
        self.hoverDelayMilliseconds = try c.decodeIfPresent(Int.self, forKey: .hoverDelayMilliseconds) ?? 160
        self.clickAction = try c.decodeIfPresent(IslandClickAction.self, forKey: .clickAction) ?? .openCompact
        self.verticalSwipeEnabled = try c.decodeIfPresent(Bool.self, forKey: .verticalSwipeEnabled) ?? true
        self.dragMagnetEnabled = try c.decodeIfPresent(Bool.self, forKey: .dragMagnetEnabled) ?? true
        self.cursorShakePouchEnabled = try c.decodeIfPresent(Bool.self, forKey: .cursorShakePouchEnabled) ?? true
        self.sneakPeekStyle = try c.decodeIfPresent(IslandSneakPeekStyle.self, forKey: .sneakPeekStyle) ?? .slimTag
        self.displayPolicy = try c.decodeIfPresent(IslandDisplayPolicy.self, forKey: .displayPolicy) ?? .followActivePointer
        self.fullScreenPolicy = try c.decodeIfPresent(IslandFullScreenPolicy.self, forKey: .fullScreenPolicy) ?? .suppressHoverKeepHotkey
        self.hideInScreenCaptureAndSharing = try c.decodeIfPresent(Bool.self, forKey: .hideInScreenCaptureAndSharing) ?? false
        self.defaultCompartment = try c.decodeIfPresent(IslandCompartment.self, forKey: .defaultCompartment) ?? .hub
        self.enabledCompartments = try c.decodeIfPresent([IslandCompartment].self, forKey: .enabledCompartments) ?? IslandCompartment.allCases
        self.quickActionIDs = try c.decodeIfPresent([IslandQuickActionID].self, forKey: .quickActionIDs) ?? IslandPreferences.defaultQuickActions
        self.showsDormantLiveWings = try c.decodeIfPresent(Bool.self, forKey: .showsDormantLiveWings) ?? true
        self.showsTrailingHairClone = try c.decodeIfPresent(Bool.self, forKey: .showsTrailingHairClone) ?? true
        let decodedPlacements = try c.decodeIfPresent([IslandWidgetPlacementConfig].self, forKey: .widgetPlacements) ?? []
        self.widgetPlacements = decodedPlacements
        if let explicitBento = try c.decodeIfPresent([IslandBentoSlotConfig].self, forKey: .bentoSlots) {
            self.bentoSlots = explicitBento
        } else {
            var migratedBento = IslandBentoSlotConfig.defaultBlackGoldLayout
            for placement in decodedPlacements where placement.enabled && placement.showInHub {
                migratedBento = IslandBentoDeckReducer.mountWidget(
                    slots: migratedBento,
                    widgetID: placement.widgetID,
                    preferredSize: placement.size
                )
            }
            self.bentoSlots = migratedBento
        }
        self.companionMode = try c.decodeIfPresent(IslandCompanionMode.self, forKey: .companionMode) ?? .wukong
        self.companionLiveliness = try c.decodeIfPresent(IslandCompanionLiveliness.self, forKey: .companionLiveliness) ?? .lively
        self = self.sanitized()
    }

    /// Returns a normalized copy guaranteeing valid delay bounds, 3–5 unique quick actions,
    /// non-empty unique compartments, unique widget IDs, valid Bento Smart Stacks, and a valid default compartment.
    public func sanitized() -> IslandPreferences {
        var copy = self
        copy.hoverDelayMilliseconds = min(400, max(80, copy.hoverDelayMilliseconds))

        var seenCompartments: Set<IslandCompartment> = []
        var cleanCompartments = copy.enabledCompartments.filter { seenCompartments.insert($0).inserted }
        if cleanCompartments.isEmpty {
            cleanCompartments = [.hub]
        }
        copy.enabledCompartments = cleanCompartments
        if !cleanCompartments.contains(copy.defaultCompartment) {
            copy.defaultCompartment = cleanCompartments[0]
        }

        var seenActions: Set<IslandQuickActionID> = []
        var cleanActions = copy.quickActionIDs.filter { seenActions.insert($0).inserted }
        if cleanActions.count > Self.maxQuickActions {
            cleanActions = Array(cleanActions.prefix(Self.maxQuickActions))
        }
        if cleanActions.count < Self.minQuickActions {
            for fallback in Self.defaultQuickActions + IslandQuickActionID.allCases where cleanActions.count < Self.minQuickActions {
                if seenActions.insert(fallback).inserted {
                    cleanActions.append(fallback)
                }
            }
        }
        copy.quickActionIDs = cleanActions

        var seenWidgets: Set<String> = []
        copy.widgetPlacements = copy.widgetPlacements.filter {
            !$0.widgetID.isEmpty && seenWidgets.insert($0.widgetID).inserted
        }
        copy.bentoSlots = IslandBentoDeckReducer.sanitizeDeck(copy.bentoSlots)
        return copy
    }

    /// Synthesizes migrated preferences from pre-ADR-024 legacy `UserSettings` fields.
    public static func migrated(
        goldRimStyle: DormantGoldRimStyle,
        weftHoverEnabled: Bool,
        detachedPosition: DetachedCapsulePosition
    ) -> IslandPreferences {
        IslandPreferences(
            rimStyle: goldRimStyle,
            detachedPosition: detachedPosition,
            hoverAction: weftHoverEnabled ? .revealWeft : .peekIsland
        )
    }

    public static let defaults = IslandPreferences()
}
