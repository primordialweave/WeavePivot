import Foundation

/// Pure allowlist & fail-open decision engine for 敛星 (`ADR-033`).
/// Modeled on `stepn1k/CapyBar` `Allowlist` so every transition is monotonic, deterministic,
/// never hides WeavePivot itself, and holds zero assertions when nothing running is hidden.
public enum MenuBarAllowlist {
    /// All system menu-bar item indices (`0...255`) preserved by default so Wi-Fi, Battery,
    /// Control Center, Input Method, and Clock remain visible while assessment mode is active.
    public static let systemItemsAllowAll: [NSNumber] = (0...255).map { NSNumber(value: $0) }

    /// System processes (`com.apple.*`) are exempt from automatic hiding.
    public static func isAppleProcess(_ bundleID: String) -> Bool {
        bundleID.lowercased().hasPrefix("com.apple.")
    }

    /// Returns whether holding a hiding restriction is actually needed right now.
    /// Avoiding unnecessary assertions keeps the system menu bar untouched (including Clock clicks)
    /// whenever no running app is currently hidden.
    public static func needsRestriction(
        runningBundleIDs: Set<String>,
        hiddenBundleIDs: Set<String>,
        temporarilyRevealedBundleIDs: Set<String>,
        ownBundleID: String
    ) -> Bool {
        let revealedLower = Set(temporarilyRevealedBundleIDs.map { $0.lowercased() })
        let ownLower = ownBundleID.lowercased()
        let effectiveHiddenLower = Set(hiddenBundleIDs.map { $0.lowercased() })
            .subtracting(revealedLower)
            .subtracting([ownLower])
        return runningBundleIDs.contains { effectiveHiddenLower.contains($0.lowercased()) }
    }

    /// Computes the monotonic sorted list of bundle identifiers permitted in the macOS top menu bar.
    /// Always includes `ownBundleID` so WeavePivot can never lock out its own control surface.
    public static func allowedBundleIdentifiers(
        runningBundleIDs: Set<String>,
        knownBundleIDs: Set<String>,
        hiddenBundleIDs: Set<String>,
        temporarilyRevealedBundleIDs: Set<String>,
        ownBundleID: String
    ) -> [String] {
        let hiddenLower = Set(hiddenBundleIDs.map { $0.lowercased() })
        var allowedByLower: [String: String] = [:]
        for id in runningBundleIDs.union(knownBundleIDs).sorted() {
            let lower = id.lowercased()
            guard !hiddenLower.contains(lower) else { continue }
            if allowedByLower[lower] == nil {
                allowedByLower[lower] = id
            }
        }
        for id in temporarilyRevealedBundleIDs.sorted() {
            let lower = id.lowercased()
            if allowedByLower[lower] == nil {
                allowedByLower[lower] = id
            }
        }
        allowedByLower[ownBundleID.lowercased()] = ownBundleID
        return allowedByLower.values.sorted()
    }

    /// Decides whether a newly launched application should be auto-collected into `hiddenBundleIDs`.
    /// Exempts Apple system apps, WeavePivot itself, already-known apps, and apps explicitly locked visible.
    public static func shouldAutoHide(
        bundleID: String,
        autoHideNewApps: Bool,
        knownBundleIDs: Set<String>,
        ownBundleID: String,
        pinnedVisibleBundleIDs: Set<String> = []
    ) -> Bool {
        guard autoHideNewApps else { return false }
        let lower = bundleID.lowercased()
        guard !lower.isEmpty, lower != ownBundleID.lowercased() else { return false }
        guard !isAppleProcess(bundleID) else { return false }
        guard !pinnedVisibleBundleIDs.contains(where: { $0.lowercased() == lower }) else { return false }
        return !knownBundleIDs.contains(where: { $0.lowercased() == lower })
    }

    /// Evaluates the effective engine for the given OS version, user preference, install eligibility,
    /// native-switch authorization (`ADR-037`), and private framework availability (`ADR-033`).
    /// When `isTemporarilyRevealed` is `true`, `.collected` apps are released while `.alwaysHidden` apps
    /// (`hasAlwaysHiddenRunningApps == true`) remain hidden under macOS 27+ Native Switches or Assessment Mode.
    public static func resolveEngine(
        macOSMajorVersion: Int,
        systemBarHidingEnabled: Bool,
        preference: MenuBarEnginePreference,
        installEligibility: MenuBarInstallEligibility,
        assessmentAvailable: Bool,
        hasActiveHiddenRunningApps: Bool,
        isTemporarilyRevealed: Bool,
        isAssessmentSuspended: Bool,
        hasAlwaysHiddenRunningApps: Bool = false,
        nativeSwitchesAuthorized: Bool = false
    ) -> MenuBarActiveEngine {
        guard systemBarHidingEnabled, hasActiveHiddenRunningApps else {
            return .publicDrawerOnly
        }
        if isTemporarilyRevealed && !hasAlwaysHiddenRunningApps {
            return .publicDrawerOnly
        }

        let canUseNativeSwitches = macOSMajorVersion >= 27 && nativeSwitchesAuthorized
        let canUseAssessment = macOSMajorVersion >= 27
            && installEligibility.isEligible
            && assessmentAvailable

        switch preference {
        case .nativeSwitchesPreferred:
            return canUseNativeSwitches ? .nativeSwitches : .publicDrawerOnly
        case .publicSpacerOnly:
            return isTemporarilyRevealed ? .publicDrawerOnly : .publicSpacer
        case .assessmentPreferred:
            if canUseAssessment {
                return isAssessmentSuspended ? .assessmentSuspended : .assessmentMode
            }
            return .publicDrawerOnly
        case .automatic:
            if canUseNativeSwitches {
                return .nativeSwitches
            }
            if canUseAssessment {
                return isAssessmentSuspended ? .assessmentSuspended : .assessmentMode
            }
            if isTemporarilyRevealed {
                return .publicDrawerOnly
            }
            return macOSMajorVersion < 27 ? .publicSpacer : .publicDrawerOnly
        }
    }
}
