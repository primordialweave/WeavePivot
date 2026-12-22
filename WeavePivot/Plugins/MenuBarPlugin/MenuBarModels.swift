import Foundation
import WeavePluginKit

/// Hiding engine preference persisted by 敛星 (`WeaveMenuBarPlugin`, ADR-033 / ADR-037).
public enum MenuBarEnginePreference: String, Codable, Sendable, CaseIterable, Equatable {
    /// Automatically prefers macOS 27+ pure-public Native Switches when authorized (`ADR-037`),
    /// otherwise falls back to Assessment Mode when eligible (`/Applications` + ABI verified),
    /// or to the public `NSStatusItem` spacer / drawer-only mode.
    case automatic
    /// Explicitly requests macOS 27+ pure-public Control Center per-app native switches (`ADR-037`),
    /// failing open to the public drawer if the single-folder bookmark has not been granted.
    case nativeSwitchesPreferred
    /// Forces 100% public API (`AXUIElement` drawer + `NSStatusItem` spacer folding).
    case publicSpacerOnly
    /// Explicitly requests macOS 27+ isolated `MenuBarClientCore` hiding when eligible,
    /// failing open to the public drawer if ineligible.
    case assessmentPreferred
}

/// Effective hiding engine currently active at runtime.
public enum MenuBarActiveEngine: String, Codable, Sendable, Equatable {
    /// No system-bar hiding is active; 敛星 acts as a pure public-API AX menu-bar drawer.
    case publicDrawerOnly
    /// Public `NSStatusItem` spacer folding is active (macOS 26 standard / macOS 27 calibrated cap).
    case publicSpacer
    /// Pure-public macOS 27+ Control Center per-app native switches are active (`ADR-037`).
    case nativeSwitches
    /// Isolated macOS 27+ `MenuBarClientCore` assessment-mode assertion is active (`ADR-033`).
    case assessmentMode
    /// Assessment mode is temporarily suspended (e.g., user clicked Clock / Notification Center).
    case assessmentSuspended
}

/// Result of checking whether the running bundle satisfies macOS 27.2+ `/Applications` assessment lock.
public enum MenuBarInstallEligibility: Equatable, Sendable {
    case eligible
    case appTranslocated
    case outsideApplications
    case launchServicesMismatch

    public var isEligible: Bool {
        self == .eligible
    }

    public var localizationKey: String {
        switch self {
        case .eligible: "plugin.menubar.install.eligible"
        case .appTranslocated: "plugin.menubar.install.translocated"
        case .outsideApplications: "plugin.menubar.install.outsideApplications"
        case .launchServicesMismatch: "plugin.menubar.install.launchServicesMismatch"
        }
    }
}

/// Discovered menu bar item belonging to a running application (via public `AXUIElement`).
public struct MenuBarItemEntry: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let bundleID: String
    public let appName: String
    /// Local `.app` bundle path when available, used by the Island deck to render the native app icon.
    public let appBundlePath: String?
    public let itemTitle: String
    public let pid: Int32
    /// `true` if the item sits behind the notch/overflow arrow or reports an offscreen/compressed AX frame.
    public let isOverflowed: Bool
    /// `true` for `com.apple.*` processes (exempt from automatic hiding by default).
    public let isSystemApp: Bool
    /// Zero-based index among this application's status items (used to target `AXPress`).
    public let itemIndex: Int

    public init(
        id: String,
        bundleID: String,
        appName: String,
        appBundlePath: String? = nil,
        itemTitle: String,
        pid: Int32,
        isOverflowed: Bool = false,
        isSystemApp: Bool = false,
        itemIndex: Int = 0
    ) {
        self.id = id
        self.bundleID = bundleID
        self.appName = appName
        self.appBundlePath = appBundlePath
        self.itemTitle = itemTitle
        self.pid = pid
        self.isOverflowed = isOverflowed
        self.isSystemApp = isSystemApp
        self.itemIndex = itemIndex
    }
}

/// Three-tier visibility classification for an application managed by 敛星 (`MB-P1-01`).
public enum MenuBarAppTier: String, Codable, Sendable, CaseIterable, Equatable {
    /// Always visible in the top system menu bar; exempt from auto-hide and collect-all.
    case pinnedVisible
    /// Standard collected state: hidden normally, temporarily released during Temporary Reveal.
    case collected
    /// Deep-hidden state: stays hidden even during Temporary Reveal; only accessible via 敛星.
    case alwaysHidden

    public var declarativeTier: JadeMenuBarAppTier {
        switch self {
        case .pinnedVisible: .pinnedVisible
        case .collected: .collected
        case .alwaysHidden: .alwaysHidden
        }
    }
}

/// Policy controlling when a temporarily allowed hidden app is re-hidden after being triggered (`MB-P1-05`).
public enum MenuBarAutoRehidePolicy: String, Codable, Sendable, CaseIterable, Equatable {
    /// Re-hide shortly after the status item's menu opens (`0.8 s`).
    case immediate
    /// Re-hide after `3 s` (balanced default).
    case after3Seconds
    /// Re-hide after `5 s`.
    case after5Seconds
    /// Re-hide after `10 s`.
    case after10Seconds
    /// Re-hide as soon as the user switches to another frontmost application (with a `15 s` safety ceiling).
    case onAppSwitch
    /// Keep the triggered icon visible until manually re-hidden or toggled.
    case manual

    public var delayNanoseconds: UInt64? {
        switch self {
        case .immediate: 800_000_000
        case .after3Seconds: 3_000_000_000
        case .after5Seconds: 5_000_000_000
        case .after10Seconds: 10_000_000_000
        case .onAppSwitch: 15_000_000_000
        case .manual: nil
        }
    }
}

/// Aggregated per-application status item representation shown in 敛星.
public struct MenuBarManagedApp: Codable, Sendable, Equatable, Identifiable {
    public var id: String { bundleID }
    public let bundleID: String
    public let appName: String
    public let appBundlePath: String?
    public let isSystemApp: Bool
    public let isRunning: Bool
    public let isOverflowed: Bool
    public let itemCount: Int
    public let primaryItemID: String?
    public let tier: MenuBarAppTier
    public let isFavoritePinned: Bool
    public let subItems: [MenuBarItemEntry]

    public init(
        bundleID: String,
        appName: String,
        appBundlePath: String? = nil,
        isSystemApp: Bool,
        isRunning: Bool,
        isOverflowed: Bool,
        itemCount: Int,
        primaryItemID: String?,
        tier: MenuBarAppTier = .pinnedVisible,
        isFavoritePinned: Bool = false,
        subItems: [MenuBarItemEntry] = []
    ) {
        self.bundleID = bundleID
        self.appName = appName
        self.appBundlePath = appBundlePath
        self.isSystemApp = isSystemApp
        self.isRunning = isRunning
        self.isOverflowed = isOverflowed
        self.itemCount = itemCount
        self.primaryItemID = primaryItemID
        self.tier = tier
        self.isFavoritePinned = isFavoritePinned
        self.subItems = subItems
    }
}

/// Persisted layout mode for 敛星's Obsidian Gold deck (`MB-P3-01`).
public enum MenuBarDeckDisplayMode: String, Codable, Sendable, Equatable, CaseIterable {
    case detailedList
    case compactStarGrid

    public var declarativeMode: JadeMenuBarDeckDisplayMode {
        switch self {
        case .detailedList: .detailedList
        case .compactStarGrid: .compactStarGrid
        }
    }
}

/// View-only status filter for 敛星's managed app list (`MB-P3-03`).
public enum MenuBarDeckFilterMode: String, Codable, Sendable, Equatable, CaseIterable {
    case all
    case running
    case collected
}

/// Read-only Apple system menu bar indicator surfaced exclusively for Settings guidance (`MB-P4-02`).
/// Never written into `hiddenBundleIDs`, `alwaysHiddenBundleIDs`, or Assessment Mode allowlists.
public struct MenuBarSystemIndicatorEntry: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let bundleID: String
    public let displayName: String
    public let widthPoints: Int?
    public let isControlCenterManaged: Bool

    public init(
        id: String,
        bundleID: String,
        displayName: String,
        widthPoints: Int? = nil,
        isControlCenterManaged: Bool = true
    ) {
        self.id = id
        self.bundleID = bundleID
        self.displayName = displayName
        self.widthPoints = widthPoints
        self.isControlCenterManaged = isControlCenterManaged
    }
}

/// Persisted user configuration stored via `PluginDataStore` (namespaced to `builtin.menubar`).
public struct MenuBarPersistedState: Codable, Sendable, Equatable {
    /// Bundle IDs in the standard `.collected` tier (hidden normally; released during Temporary Reveal).
    public var hiddenBundleIDs: Set<String>
    /// Bundle IDs in the `.alwaysHidden` tier (stay hidden even during Temporary Reveal).
    public var alwaysHiddenBundleIDs: Set<String>
    /// Bundle IDs explicitly locked visible in the top bar (exempt from `autoHideNewApps`).
    public var pinnedVisibleBundleIDs: Set<String>
    /// All known bundle IDs ever observed in the menu bar (keeps allowlist monotonic on relaunch).
    public var knownBundleIDs: Set<String>
    /// Display names cached for known bundle IDs so settings remain readable even when an app is closed.
    public var knownAppNames: [String: String]
    /// Bundle IDs starred/pinned to the top Favorites section of the 敛星 deck.
    public var pinnedBundleIDs: Set<String>
    /// Deterministic display order for `pinnedBundleIDs` (`MB-P1-03`).
    public var pinnedOrder: [String]
    /// Master switch for actually hiding collected/always-hidden apps in the top system bar (default OFF per ADR-033).
    public var systemBarHidingEnabled: Bool
    /// Automatically collect newly launched non-Apple menu-bar apps into `hiddenBundleIDs`.
    public var autoHideNewApps: Bool
    /// Preferred hiding backend strategy.
    public var enginePreference: MenuBarEnginePreference
    /// Auto-rehide policy after clicking a hidden app from 敛星 (`MB-P1-05`).
    public var autoRehidePolicy: MenuBarAutoRehidePolicy
    /// Display-Aware policy applied when primary display is `.externalWide` (`MB-P2-01`).
    public var wideDisplayPolicy: MenuBarWideDisplayPolicy
    /// Custom hidden bundle IDs applied on `.externalWide` when `wideDisplayPolicy == .customProfile` (`MB-P2-01`).
    public var wideDisplayHiddenBundleIDs: Set<String>
    /// Privacy overlay applied while Mist Shield (`雾隐盾`) is enabled (`MB-P2-02`).
    public var mistShieldPolicy: MenuBarMistShieldPolicy
    /// Extra bundle IDs hidden during Mist Shield when `mistShieldPolicy == .hideAdditionalApps` (`MB-P2-02`).
    public var mistShieldHiddenBundleIDs: Set<String>
    /// Enables automatic linkage with WeavePivot's `WorkspaceProfile` scenario switcher (`MB-P2-02`).
    public var scenarioLinkageEnabled: Bool
    /// Explicit per-scenario profile bindings keyed by `WorkspaceProfile` ID (`MB-P2-02`).
    public var scenarioBindings: [String: MenuBarScenarioProfileBinding]
    /// Smart auto-collection policy for newly launched apps (`MB-P2-03`).
    public var autoHidePolicy: MenuBarAutoHidePolicy
    /// Releases `batteryVisibleBundleIDs` (or curated power monitors) automatically on battery power (`MB-P2-03`).
    public var batteryRevealEnabled: Bool
    /// Custom bundle IDs released on battery / low-power state (`MB-P2-03`).
    public var batteryVisibleBundleIDs: Set<String>
    /// Persisted layout mode (`detailedList` vs `compactStarGrid`) for 敛星's deck (`MB-P3-01`).
    public var deckDisplayMode: MenuBarDeckDisplayMode
    /// Opt-in hover-to-open popover on 敛星's standalone menu bar icon (`MB-P3-02`, default OFF).
    public var hoverRevealPopoverEnabled: Bool
    /// Opt-in gentle scroll wheel on the top menu bar blank zone to toggle Temporary Reveal (`MB-P3-02`, default OFF).
    public var menuBarScrollRevealEnabled: Bool
    /// Opt-in read-only Control Center system indicator occupancy guide in Settings (`MB-P4-02`, default OFF).
    public var showSystemIndicatorsGuide: Bool
    /// Pre-WeavePivot `isAllowed` baseline for bundle IDs currently suppressed by Native Switches (`ADR-037`).
    /// Never exported into portable JSON configs (`MenuBarConfigTransfer`).
    public var nativeSwitchOriginalAllowedByBundleID: [String: Bool]

    public init(
        hiddenBundleIDs: Set<String> = [],
        knownBundleIDs: Set<String> = [],
        knownAppNames: [String: String] = [:],
        pinnedBundleIDs: Set<String> = [],
        systemBarHidingEnabled: Bool = false,
        autoHideNewApps: Bool = false,
        enginePreference: MenuBarEnginePreference = .automatic,
        alwaysHiddenBundleIDs: Set<String> = [],
        pinnedVisibleBundleIDs: Set<String> = [],
        pinnedOrder: [String] = [],
        autoRehidePolicy: MenuBarAutoRehidePolicy = .after3Seconds,
        wideDisplayPolicy: MenuBarWideDisplayPolicy = .followDefault,
        wideDisplayHiddenBundleIDs: Set<String> = [],
        mistShieldPolicy: MenuBarMistShieldPolicy = .hideAllThirdParty,
        mistShieldHiddenBundleIDs: Set<String> = [],
        scenarioLinkageEnabled: Bool = true,
        scenarioBindings: [String: MenuBarScenarioProfileBinding] = [:],
        autoHidePolicy: MenuBarAutoHidePolicy? = nil,
        batteryRevealEnabled: Bool = false,
        batteryVisibleBundleIDs: Set<String> = [],
        deckDisplayMode: MenuBarDeckDisplayMode = .detailedList,
        hoverRevealPopoverEnabled: Bool = false,
        menuBarScrollRevealEnabled: Bool = false,
        showSystemIndicatorsGuide: Bool = false,
        nativeSwitchOriginalAllowedByBundleID: [String: Bool] = [:]
    ) {
        self.hiddenBundleIDs = hiddenBundleIDs
        self.alwaysHiddenBundleIDs = alwaysHiddenBundleIDs.subtracting(hiddenBundleIDs)
        self.pinnedVisibleBundleIDs = pinnedVisibleBundleIDs
            .subtracting(hiddenBundleIDs)
            .subtracting(alwaysHiddenBundleIDs)
        self.knownBundleIDs = knownBundleIDs
        self.knownAppNames = knownAppNames
        self.pinnedBundleIDs = pinnedBundleIDs
        self.pinnedOrder = Self.normalizedPinnedOrder(pinnedOrder, pinnedSet: pinnedBundleIDs)
        self.systemBarHidingEnabled = systemBarHidingEnabled
        let resolvedAutoHidePolicy = autoHidePolicy ?? (autoHideNewApps ? .always : .off)
        self.autoHidePolicy = resolvedAutoHidePolicy
        self.autoHideNewApps = resolvedAutoHidePolicy != .off
        self.enginePreference = enginePreference
        self.autoRehidePolicy = autoRehidePolicy
        self.wideDisplayPolicy = wideDisplayPolicy
        self.wideDisplayHiddenBundleIDs = wideDisplayHiddenBundleIDs
        self.mistShieldPolicy = mistShieldPolicy
        self.mistShieldHiddenBundleIDs = mistShieldHiddenBundleIDs
        self.scenarioLinkageEnabled = scenarioLinkageEnabled
        self.scenarioBindings = scenarioBindings
        self.batteryRevealEnabled = batteryRevealEnabled
        self.batteryVisibleBundleIDs = batteryVisibleBundleIDs
        self.deckDisplayMode = deckDisplayMode
        self.hoverRevealPopoverEnabled = hoverRevealPopoverEnabled
        self.menuBarScrollRevealEnabled = menuBarScrollRevealEnabled
        self.showSystemIndicatorsGuide = showSystemIndicatorsGuide
        self.nativeSwitchOriginalAllowedByBundleID = nativeSwitchOriginalAllowedByBundleID
    }

    private enum CodingKeys: String, CodingKey {
        case hiddenBundleIDs
        case alwaysHiddenBundleIDs
        case pinnedVisibleBundleIDs
        case knownBundleIDs
        case knownAppNames
        case pinnedBundleIDs
        case pinnedOrder
        case systemBarHidingEnabled
        case autoHideNewApps
        case enginePreference
        case autoRehidePolicy
        case wideDisplayPolicy
        case wideDisplayHiddenBundleIDs
        case mistShieldPolicy
        case mistShieldHiddenBundleIDs
        case scenarioLinkageEnabled
        case scenarioBindings
        case autoHidePolicy
        case batteryRevealEnabled
        case batteryVisibleBundleIDs
        case deckDisplayMode
        case hoverRevealPopoverEnabled
        case menuBarScrollRevealEnabled
        case showSystemIndicatorsGuide
        case nativeSwitchOriginalAllowedByBundleID
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decodedHidden = try container.decodeIfPresent(Set<String>.self, forKey: .hiddenBundleIDs) ?? []
        let decodedAlwaysHidden = try container.decodeIfPresent(Set<String>.self, forKey: .alwaysHiddenBundleIDs) ?? []
        let decodedPinnedVisible = try container.decodeIfPresent(Set<String>.self, forKey: .pinnedVisibleBundleIDs) ?? []
        let decodedKnown = try container.decodeIfPresent(Set<String>.self, forKey: .knownBundleIDs) ?? []
        let decodedNames = try container.decodeIfPresent([String: String].self, forKey: .knownAppNames) ?? [:]
        let decodedPinned = try container.decodeIfPresent(Set<String>.self, forKey: .pinnedBundleIDs) ?? []
        let decodedPinnedOrder = try container.decodeIfPresent([String].self, forKey: .pinnedOrder) ?? []
        let decodedHidingEnabled = try container.decodeIfPresent(Bool.self, forKey: .systemBarHidingEnabled) ?? false
        let decodedAutoHide = try container.decodeIfPresent(Bool.self, forKey: .autoHideNewApps) ?? false
        let decodedPreference = try container.decodeIfPresent(MenuBarEnginePreference.self, forKey: .enginePreference) ?? .automatic
        let decodedRehidePolicy = try container.decodeIfPresent(MenuBarAutoRehidePolicy.self, forKey: .autoRehidePolicy) ?? .after3Seconds
        let decodedWidePolicy = try container.decodeIfPresent(MenuBarWideDisplayPolicy.self, forKey: .wideDisplayPolicy) ?? .followDefault
        let decodedWideHidden = try container.decodeIfPresent(Set<String>.self, forKey: .wideDisplayHiddenBundleIDs) ?? []
        let decodedMistPolicy = try container.decodeIfPresent(MenuBarMistShieldPolicy.self, forKey: .mistShieldPolicy) ?? .hideAllThirdParty
        let decodedMistHidden = try container.decodeIfPresent(Set<String>.self, forKey: .mistShieldHiddenBundleIDs) ?? []
        let decodedScenarioLinkage = try container.decodeIfPresent(Bool.self, forKey: .scenarioLinkageEnabled) ?? true
        let decodedScenarioBindings = try container.decodeIfPresent([String: MenuBarScenarioProfileBinding].self, forKey: .scenarioBindings) ?? [:]
        let decodedAutoHidePolicy = try container.decodeIfPresent(MenuBarAutoHidePolicy.self, forKey: .autoHidePolicy)
            ?? (decodedAutoHide ? .always : .off)
        let decodedBatteryReveal = try container.decodeIfPresent(Bool.self, forKey: .batteryRevealEnabled) ?? false
        let decodedBatteryVisible = try container.decodeIfPresent(Set<String>.self, forKey: .batteryVisibleBundleIDs) ?? []
        let decodedDisplayMode = try container.decodeIfPresent(MenuBarDeckDisplayMode.self, forKey: .deckDisplayMode) ?? .detailedList
        let decodedHoverReveal = try container.decodeIfPresent(Bool.self, forKey: .hoverRevealPopoverEnabled) ?? false
        let decodedScrollReveal = try container.decodeIfPresent(Bool.self, forKey: .menuBarScrollRevealEnabled) ?? false
        let decodedSystemGuide = try container.decodeIfPresent(Bool.self, forKey: .showSystemIndicatorsGuide) ?? false
        let decodedNativeBaseline = try container.decodeIfPresent([String: Bool].self, forKey: .nativeSwitchOriginalAllowedByBundleID) ?? [:]

        // Enforce tier mutual exclusion on decode (alwaysHidden > collected > pinnedVisible).
        self.alwaysHiddenBundleIDs = decodedAlwaysHidden
        self.hiddenBundleIDs = decodedHidden.subtracting(decodedAlwaysHidden)
        self.pinnedVisibleBundleIDs = decodedPinnedVisible
            .subtracting(decodedAlwaysHidden)
            .subtracting(self.hiddenBundleIDs)
        self.knownBundleIDs = decodedKnown
        self.knownAppNames = decodedNames
        self.pinnedBundleIDs = decodedPinned
        self.pinnedOrder = Self.normalizedPinnedOrder(decodedPinnedOrder, pinnedSet: decodedPinned)
        self.systemBarHidingEnabled = decodedHidingEnabled
        self.autoHidePolicy = decodedAutoHidePolicy
        self.autoHideNewApps = decodedAutoHidePolicy != .off
        self.enginePreference = decodedPreference
        self.autoRehidePolicy = decodedRehidePolicy
        self.wideDisplayPolicy = decodedWidePolicy
        self.wideDisplayHiddenBundleIDs = decodedWideHidden
        self.mistShieldPolicy = decodedMistPolicy
        self.mistShieldHiddenBundleIDs = decodedMistHidden
        self.scenarioLinkageEnabled = decodedScenarioLinkage
        self.scenarioBindings = decodedScenarioBindings
        self.batteryRevealEnabled = decodedBatteryReveal
        self.batteryVisibleBundleIDs = decodedBatteryVisible
        self.deckDisplayMode = decodedDisplayMode
        self.hoverRevealPopoverEnabled = decodedHoverReveal
        self.menuBarScrollRevealEnabled = decodedScrollReveal
        self.showSystemIndicatorsGuide = decodedSystemGuide
        self.nativeSwitchOriginalAllowedByBundleID = decodedNativeBaseline
    }

    /// Union of `.collected` and `.alwaysHidden` bundle identifiers.
    public var allHiddenBundleIDs: Set<String> {
        hiddenBundleIDs.union(alwaysHiddenBundleIDs)
    }

    /// Returns the effective three-tier classification for `bundleID`.
    public func tier(for bundleID: String) -> MenuBarAppTier {
        if alwaysHiddenBundleIDs.contains(bundleID) {
            return .alwaysHidden
        }
        if hiddenBundleIDs.contains(bundleID) {
            return .collected
        }
        return .pinnedVisible
    }

    /// Assigns `bundleID` to exactly one tier, maintaining mutual exclusion across all three tier sets.
    public mutating func setTier(_ tier: MenuBarAppTier, for bundleID: String) {
        hiddenBundleIDs.remove(bundleID)
        alwaysHiddenBundleIDs.remove(bundleID)
        pinnedVisibleBundleIDs.remove(bundleID)
        switch tier {
        case .pinnedVisible:
            pinnedVisibleBundleIDs.insert(bundleID)
        case .collected:
            hiddenBundleIDs.insert(bundleID)
        case .alwaysHidden:
            alwaysHiddenBundleIDs.insert(bundleID)
        }
        knownBundleIDs.insert(bundleID)
    }

    /// Toggles starred favorite status while maintaining deterministic `pinnedOrder`.
    public mutating func toggleFavoritePin(_ bundleID: String) {
        if pinnedBundleIDs.contains(bundleID) {
            pinnedBundleIDs.remove(bundleID)
            pinnedOrder.removeAll { $0 == bundleID }
        } else {
            pinnedBundleIDs.insert(bundleID)
            pinnedOrder.removeAll { $0 == bundleID }
            pinnedOrder.append(bundleID)
        }
    }

    /// Moves a favorite-pinned app up (`delta < 0`) or down (`delta > 0`) in `pinnedOrder`.
    @discardableResult
    public mutating func moveFavoritePin(_ bundleID: String, by delta: Int) -> Bool {
        pinnedOrder = Self.normalizedPinnedOrder(pinnedOrder, pinnedSet: pinnedBundleIDs)
        guard let index = pinnedOrder.firstIndex(of: bundleID) else { return false }
        let target = max(0, min(pinnedOrder.count - 1, index + delta))
        guard target != index else { return false }
        let entry = pinnedOrder.remove(at: index)
        pinnedOrder.insert(entry, at: target)
        return true
    }

    /// Keeps `pinnedOrder` deduplicated and synchronized with `pinnedBundleIDs`.
    public static func normalizedPinnedOrder(_ order: [String], pinnedSet: Set<String>) -> [String] {
        var seen: Set<String> = []
        var result: [String] = []
        result.reserveCapacity(pinnedSet.count)
        for id in order where pinnedSet.contains(id) && seen.insert(id).inserted {
            result.append(id)
        }
        for id in pinnedSet.sorted() where seen.insert(id).inserted {
            result.append(id)
        }
        return result
    }
}

/// Snapshot of the hiding engine's live runtime status for UI & diagnostics.
public struct MenuBarEngineSnapshot: Sendable, Equatable {
    public let activeEngine: MenuBarActiveEngine
    public let installEligibility: MenuBarInstallEligibility
    public let assessmentFrameworkAvailable: Bool
    public let assessmentDetail: String
    public let nativeSwitchesAuthorized: Bool
    public let isTemporarilyRevealed: Bool
    public let activeHiddenCount: Int
    public let lastFailureReason: String?
    public let displayEnvironment: MenuBarDisplayEnvironment
    public let powerState: MenuBarPowerSourceState

    public init(
        activeEngine: MenuBarActiveEngine = .publicDrawerOnly,
        installEligibility: MenuBarInstallEligibility = .outsideApplications,
        assessmentFrameworkAvailable: Bool = false,
        assessmentDetail: String = "",
        nativeSwitchesAuthorized: Bool = false,
        isTemporarilyRevealed: Bool = false,
        activeHiddenCount: Int = 0,
        lastFailureReason: String? = nil,
        displayEnvironment: MenuBarDisplayEnvironment = .notchCompact,
        powerState: MenuBarPowerSourceState = .acPower
    ) {
        self.activeEngine = activeEngine
        self.installEligibility = installEligibility
        self.assessmentFrameworkAvailable = assessmentFrameworkAvailable
        self.assessmentDetail = assessmentDetail
        self.nativeSwitchesAuthorized = nativeSwitchesAuthorized
        self.isTemporarilyRevealed = isTemporarilyRevealed
        self.activeHiddenCount = activeHiddenCount
        self.lastFailureReason = lastFailureReason
        self.displayEnvironment = displayEnvironment
        self.powerState = powerState
    }
}

/// Host bridge closures injected by `ApplicationController` (Layer 5 composition root).
public struct MenuBarPluginHostActions: Sendable {
    public let isMistEnabled: @MainActor @Sendable () -> Bool
    public let currentWorkspaceProfileID: @MainActor @Sendable () -> String?
    public let localize: @MainActor @Sendable (_ key: String, _ fallback: String) -> String
    public let openAccessibilitySettings: @MainActor @Sendable () -> Void
    public let showToast: @MainActor @Sendable (_ message: String, _ isWarning: Bool) -> Void
    public let refreshIslandWidgets: @MainActor @Sendable () -> Void
    public let openCompartment: @MainActor @Sendable () -> Void
    public let openQuickSearch: @MainActor @Sendable () -> Void
    public let openDropdown: @MainActor @Sendable () -> Void
    public let onGestureRevealConfigChanged: @MainActor @Sendable (_ hoverRevealPopover: Bool, _ scrollRevealTopBar: Bool) -> Void
    public let onSettingsChanged: @MainActor @Sendable () -> Void

    public init(
        isMistEnabled: @escaping @MainActor @Sendable () -> Bool = { false },
        currentWorkspaceProfileID: @escaping @MainActor @Sendable () -> String? = { nil },
        localize: @escaping @MainActor @Sendable (_ key: String, _ fallback: String) -> String = { _, fallback in fallback },
        openAccessibilitySettings: @escaping @MainActor @Sendable () -> Void = {},
        showToast: @escaping @MainActor @Sendable (_ message: String, _ isWarning: Bool) -> Void = { _, _ in },
        refreshIslandWidgets: @escaping @MainActor @Sendable () -> Void = {},
        openCompartment: @escaping @MainActor @Sendable () -> Void = {},
        openQuickSearch: @escaping @MainActor @Sendable () -> Void = {},
        openDropdown: @escaping @MainActor @Sendable () -> Void = {},
        onGestureRevealConfigChanged: @escaping @MainActor @Sendable (_ hoverRevealPopover: Bool, _ scrollRevealTopBar: Bool) -> Void = { _, _ in },
        onSettingsChanged: @escaping @MainActor @Sendable () -> Void = {}
    ) {
        self.isMistEnabled = isMistEnabled
        self.currentWorkspaceProfileID = currentWorkspaceProfileID
        self.localize = localize
        self.openAccessibilitySettings = openAccessibilitySettings
        self.showToast = showToast
        self.refreshIslandWidgets = refreshIslandWidgets
        self.openCompartment = openCompartment
        self.openQuickSearch = openQuickSearch
        self.openDropdown = openDropdown
        self.onGestureRevealConfigChanged = onGestureRevealConfigChanged
        self.onSettingsChanged = onSettingsChanged
    }
}
