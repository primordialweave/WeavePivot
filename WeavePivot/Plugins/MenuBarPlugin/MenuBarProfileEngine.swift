import Foundation

/// Classified primary display topology for Display-Aware menu bar profiles (`MB-P2-01`).
public enum MenuBarDisplayEnvironment: String, Codable, Sendable, Equatable {
    /// Built-in notched display (both auxiliary top areas present) or narrow viewport (`< 1600 pt`).
    case notchCompact
    /// Non-notched external/wide display (`>= 1600 pt` width).
    case externalWide

    /// Minimum horizontal point width for a non-notched display to be treated as wide.
    public static let wideDisplayMinWidthPoints: Double = 1600

    /// Pure classification helper so multi-display geometry rules stay 100% unit-testable without `NSScreen`.
    public static func classify(
        hasPhysicalNotch: Bool,
        screenWidthPoints: Double
    ) -> MenuBarDisplayEnvironment {
        if hasPhysicalNotch {
            return .notchCompact
        }
        return screenWidthPoints >= wideDisplayMinWidthPoints ? .externalWide : .notchCompact
    }
}

/// Strategy applied automatically when the primary display is classified as `.externalWide` (`MB-P2-01`).
public enum MenuBarWideDisplayPolicy: String, Codable, Sendable, CaseIterable, Equatable {
    /// Keep the exact same hiding rules as on a notched/compact screen.
    case followDefault
    /// Release standard `.collected` items on wide external monitors; keep only `.alwaysHidden` tucked away.
    case onlyAlwaysHidden
    /// Hide a dedicated bundle-ID subset (`wideDisplayHiddenBundleIDs`) plus `.alwaysHidden` on wide displays.
    case customProfile
}

/// Privacy overlay applied to the menu bar whenever WeavePivot's Mist Shield (`雾隐盾`) is enabled (`MB-P2-02`).
public enum MenuBarMistShieldPolicy: String, Codable, Sendable, CaseIterable, Equatable {
    /// Do not alter menu bar visibility when Mist Shield activates.
    case off
    /// Hide `mistShieldHiddenBundleIDs` on top of the active profile while Mist Shield is active.
    case hideAdditionalApps
    /// Strictly hide every manageable third-party menu bar app while Mist Shield is active.
    case hideAllThirdParty
}

/// Per-WorkspaceProfile hiding mode for WeavePivot scenario linkage (`MB-P2-02`).
public enum MenuBarScenarioHidingMode: String, Codable, Sendable, CaseIterable, Equatable {
    /// Inherit the active display/default profile unchanged.
    case inherit
    /// Release `.collected` items and keep only `.alwaysHidden` hidden.
    case onlyAlwaysHidden
    /// Hide all manageable third-party apps (built-in default for `focusPresentation`).
    case hideAllThirdParty
    /// Hide a custom set of bundle IDs (`customHiddenBundleIDs`) plus `.alwaysHidden`.
    case customSet
}

/// Persisted rule binding a `WorkspaceProfile` ID (built-in raw value or custom UUID string) to a hiding mode.
public struct MenuBarScenarioProfileBinding: Codable, Sendable, Equatable {
    public var mode: MenuBarScenarioHidingMode
    public var customHiddenBundleIDs: Set<String>

    public init(
        mode: MenuBarScenarioHidingMode = .inherit,
        customHiddenBundleIDs: Set<String> = []
    ) {
        self.mode = mode
        self.customHiddenBundleIDs = customHiddenBundleIDs
    }
}

/// Smart auto-collection policy for newly launched third-party menu bar apps (`MB-P2-03`).
public enum MenuBarAutoHidePolicy: String, Codable, Sendable, CaseIterable, Equatable {
    /// Never automatically collect newly launched apps.
    case off
    /// Always collect newly launched non-Apple, non-pinned apps into `.collected`.
    case always
    /// Automatically collect newly launched apps only on `.notchCompact` displays when menu bar overflow is detected.
    case onNotchOverflow
}

/// Event-driven power source classification from public `IOKit.ps` + `ProcessInfo` (`MB-P2-03`).
public enum MenuBarPowerSourceState: String, Codable, Sendable, Equatable {
    case acPower
    case battery
    case lowBattery

    public var isOnBattery: Bool {
        self == .battery || self == .lowBattery
    }
}

/// Pure, non-mutating runtime resolution output consumed by `WeaveMenuBarPlugin.reconcileHidingEngine()`.
public struct MenuBarEffectiveResolution: Sendable, Equatable {
    /// Full set of bundle IDs that should be hidden right now (before Temporary Reveal filtering).
    public let effectiveHiddenBundleIDs: Set<String>
    /// Subset of `effectiveHiddenBundleIDs` that stays hidden even during global Temporary Reveal
    /// (`.alwaysHidden` + active Mist Shield privacy overlay).
    public let strictHiddenBundleIDs: Set<String>
    /// Bundle IDs temporarily allowed right now (global Temporary Reveal for non-strict hidden apps + per-app clicks).
    public let effectiveTemporarilyRevealedBundleIDs: Set<String>
    /// Active effective hiding count among currently running manageable apps (excluding temporarily revealed ones).
    public let activeHiddenRunningCount: Int

    public init(
        effectiveHiddenBundleIDs: Set<String>,
        strictHiddenBundleIDs: Set<String>,
        effectiveTemporarilyRevealedBundleIDs: Set<String>,
        activeHiddenRunningCount: Int
    ) {
        self.effectiveHiddenBundleIDs = effectiveHiddenBundleIDs
        self.strictHiddenBundleIDs = strictHiddenBundleIDs
        self.effectiveTemporarilyRevealedBundleIDs = effectiveTemporarilyRevealedBundleIDs
        self.activeHiddenRunningCount = activeHiddenRunningCount
    }
}

/// Pure composition engine for Phase 2 Display-Aware, WorkspaceProfile, Mist Shield, and Smart Trigger rules.
///
/// Never mutates `MenuBarPersistedState`; exiting Mist Shield, unplugging a display, or switching scenarios
/// atomically restores the user's persisted layout without data loss.
public enum MenuBarProfileEngine {
    /// Built-in WeavePivot `WorkspaceProfile.focusPresentation.rawValue`.
    public static let focusPresentationProfileID = "focusPresentation"

    /// Curated well-known battery/power monitor apps released on battery power when `batteryRevealEnabled` is on
    /// and the user has not customized `batteryVisibleBundleIDs`.
    public static let defaultBatteryMonitorBundleIDs: Set<String> = [
        "com.apphousekitchen.aldente-pro",
        "com.apphousekitchen.aldente-free",
        "com.davidwernhart.Helper",
        "com.bjango.istatmenus",
        "com.bjango.istatmenus.status",
        "eu.exelban.Stats",
        "com.coconut-flavour.coconutBattery",
        "software.micropixels.BatFi",
        "com.magnet.endurance",
    ]

    /// Computes the non-destructive effective hidden, strict-hidden, and temporarily revealed bundle sets.
    public static func resolveEffectiveSets(
        state: MenuBarPersistedState,
        runningBundleIDs: Set<String>,
        isTemporarilyRevealed: Bool,
        temporarilyAllowedBundleIDs: Set<String>,
        displayEnvironment: MenuBarDisplayEnvironment,
        activeWorkspaceProfileID: String?,
        isMistShieldEnabled: Bool,
        powerState: MenuBarPowerSourceState,
        ownBundleID: String
    ) -> MenuBarEffectiveResolution {
        let manageableRunning = runningBundleIDs.filter {
            !$0.isEmpty && $0 != ownBundleID && !MenuBarAllowlist.isAppleProcess($0)
        }

        // 1. Base persisted tiers
        var effectiveHidden = state.hiddenBundleIDs.union(state.alwaysHiddenBundleIDs)
        var strictHidden = state.alwaysHiddenBundleIDs

        // 2. Display-Aware profile override on `.externalWide` (`MB-P2-01`)
        if displayEnvironment == .externalWide {
            switch state.wideDisplayPolicy {
            case .followDefault:
                break
            case .onlyAlwaysHidden:
                effectiveHidden = state.alwaysHiddenBundleIDs
            case .customProfile:
                effectiveHidden = state.wideDisplayHiddenBundleIDs.union(state.alwaysHiddenBundleIDs)
            }
        }

        // 3. WeavePivot WorkspaceProfile scenario linkage (`MB-P2-02`)
        if state.scenarioLinkageEnabled, let profileID = activeWorkspaceProfileID, !profileID.isEmpty {
            let binding = resolvedScenarioBinding(for: profileID, in: state)
            switch binding.mode {
            case .inherit:
                break
            case .onlyAlwaysHidden:
                effectiveHidden = state.alwaysHiddenBundleIDs
            case .hideAllThirdParty:
                effectiveHidden.formUnion(manageableRunning)
            case .customSet:
                effectiveHidden = binding.customHiddenBundleIDs.union(state.alwaysHiddenBundleIDs)
            }
        }

        // 4. Mist Shield (`雾隐盾`) privacy overlay (`MB-P2-02`)
        var mistStrictOverlay: Set<String> = []
        if isMistShieldEnabled {
            switch state.mistShieldPolicy {
            case .off:
                break
            case .hideAdditionalApps:
                mistStrictOverlay = state.mistShieldHiddenBundleIDs
            case .hideAllThirdParty:
                mistStrictOverlay = manageableRunning.union(effectiveHidden)
            }
            effectiveHidden.formUnion(mistStrictOverlay)
            strictHidden.formUnion(mistStrictOverlay)
        }

        // 5. Battery / Low-Power smart release (`MB-P2-03`)
        // Mist Shield `.hideAllThirdParty` always wins for privacy; otherwise release configured power-monitor apps.
        let mistBlocksBatteryReveal = isMistShieldEnabled && state.mistShieldPolicy == .hideAllThirdParty
        if state.batteryRevealEnabled && powerState.isOnBattery && !mistBlocksBatteryReveal {
            let releaseCandidates = state.batteryVisibleBundleIDs.isEmpty
                ? defaultBatteryMonitorBundleIDs
                : state.batteryVisibleBundleIDs
            let releasable = releaseCandidates.subtracting(mistStrictOverlay)
            effectiveHidden.subtract(releasable)
            strictHidden.subtract(releasable)
        }

        // Sanitize out ownBundleID and Apple system processes unconditionally.
        effectiveHidden = effectiveHidden.filter {
            !$0.isEmpty && $0 != ownBundleID && !MenuBarAllowlist.isAppleProcess($0)
        }
        strictHidden = strictHidden.intersection(effectiveHidden)

        // 6. Temporary Reveal releases non-strict hidden apps ONLY; per-app temporary allow still unlocks single clicks.
        let releasableHidden = effectiveHidden.subtracting(strictHidden)
        let effectiveTemporarilyRevealed: Set<String> = isTemporarilyRevealed
            ? releasableHidden.union(temporarilyAllowedBundleIDs)
            : temporarilyAllowedBundleIDs

        let activeHiddenRunningCount = manageableRunning
            .intersection(effectiveHidden)
            .subtracting(effectiveTemporarilyRevealed)
            .count

        return MenuBarEffectiveResolution(
            effectiveHiddenBundleIDs: effectiveHidden,
            strictHiddenBundleIDs: strictHidden,
            effectiveTemporarilyRevealedBundleIDs: effectiveTemporarilyRevealed,
            activeHiddenRunningCount: activeHiddenRunningCount
        )
    }

    /// Resolves the active `MenuBarScenarioProfileBinding`, applying the built-in `focusPresentation`
    /// default (`.hideAllThirdParty`) unless the user persisted an explicit binding for it.
    public static func resolvedScenarioBinding(
        for profileID: String,
        in state: MenuBarPersistedState
    ) -> MenuBarScenarioProfileBinding {
        if let explicit = state.scenarioBindings[profileID] {
            return explicit
        }
        if profileID == focusPresentationProfileID {
            return MenuBarScenarioProfileBinding(mode: .hideAllThirdParty)
        }
        return MenuBarScenarioProfileBinding(mode: .inherit)
    }

    /// Evaluates whether a newly launched application should be automatically collected (`MB-P2-03`).
    public static func shouldAutoHideNewApp(
        bundleID: String,
        policy: MenuBarAutoHidePolicy,
        knownBundleIDs: Set<String>,
        ownBundleID: String,
        pinnedVisibleBundleIDs: Set<String>,
        displayEnvironment: MenuBarDisplayEnvironment,
        hasOverflowedItems: Bool
    ) -> Bool {
        let triggerAllowed: Bool = switch policy {
        case .off:
            false
        case .always:
            true
        case .onNotchOverflow:
            displayEnvironment == .notchCompact && hasOverflowedItems
        }
        guard triggerAllowed else { return false }
        return MenuBarAllowlist.shouldAutoHide(
            bundleID: bundleID,
            autoHideNewApps: true,
            knownBundleIDs: knownBundleIDs,
            ownBundleID: ownBundleID,
            pinnedVisibleBundleIDs: pinnedVisibleBundleIDs
        )
    }

    /// Pure classifier for public `IOKit.ps` power snapshots so power rules are deterministic in unit tests.
    public static func classifyPowerState(
        isOnBattery: Bool,
        batteryPercentage: Int?,
        isLowPowerModeEnabled: Bool
    ) -> MenuBarPowerSourceState {
        guard isOnBattery else { return .acPower }
        if isLowPowerModeEnabled {
            return .lowBattery
        }
        if let pct = batteryPercentage, pct <= 25 {
            return .lowBattery
        }
        return .battery
    }
}
