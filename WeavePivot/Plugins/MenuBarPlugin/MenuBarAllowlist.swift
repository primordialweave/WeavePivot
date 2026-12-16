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
        bundleID.hasPrefix("com.apple.")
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
        let effectiveHidden = hiddenBundleIDs
            .subtracting(temporarilyRevealedBundleIDs)
            .subtracting([ownBundleID])
        return !runningBundleIDs.isDisjoint(with: effectiveHidden)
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
        var allowed = runningBundleIDs.union(knownBundleIDs)
        allowed.subtract(hiddenBundleIDs)
        allowed.formUnion(temporarilyRevealedBundleIDs)
        allowed.insert(ownBundleID)
        return allowed.sorted()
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
        guard !bundleID.isEmpty, bundleID != ownBundleID else { return false }
        guard !isAppleProcess(bundleID) else { return false }
        guard !pinnedVisibleBundleIDs.contains(bundleID) else { return false }
        return !knownBundleIDs.contains(bundleID)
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
