import AppKit
import Foundation

/// Pure, unit-testable `/Applications` install-location verifier for macOS 27.2+ Assessment Mode (`ADR-033`).
/// Mirrors `stepn1k/CapyBar` `InstallLocation`: `MenuBarAgent` on macOS 27.2+ only honors assessment
/// allowlists when LaunchServices resolves the running bundle inside `/Applications`.
public enum MenuBarInstallLocation {
    public static let canonicalApplicationsPrefix = "/Applications/"

    /// Evaluates install eligibility from explicit paths (pure function for deterministic unit tests).
    public static func evaluate(
        bundlePath: String,
        launchServicesResolvedPath: String?
    ) -> MenuBarInstallEligibility {
        let normalizedBundle = normalize(bundlePath)
        if normalizedBundle.contains("/AppTranslocation/") {
            return .appTranslocated
        }
        guard normalizedBundle.hasPrefix(canonicalApplicationsPrefix) else {
            return .outsideApplications
        }
        if let resolved = launchServicesResolvedPath {
            let normalizedResolved = normalize(resolved)
            if normalizedResolved != normalizedBundle {
                return .launchServicesMismatch
            }
        }
        return .eligible
    }

    /// Checks the currently running process bundle against `/Applications/` and LaunchServices.
    public static func currentProcessEligibility(
        bundle: Bundle = .main,
        workspace: NSWorkspace = .shared
    ) -> MenuBarInstallEligibility {
        let bundlePath = bundle.bundleURL.resolvingSymlinksInPath().path
        let resolvedPath: String?
        if let bundleID = bundle.bundleIdentifier,
           let lsURL = workspace.urlForApplication(withBundleIdentifier: bundleID) {
            resolvedPath = lsURL.resolvingSymlinksInPath().path
        } else {
            resolvedPath = nil
        }
        return evaluate(bundlePath: bundlePath, launchServicesResolvedPath: resolvedPath)
    }

    private static func normalize(_ rawPath: String) -> String {
        var path = URL(fileURLWithPath: rawPath).standardizedFileURL.path
        while path.count > 1 && path.hasSuffix("/") {
            path.removeLast()
        }
        return path
    }
}
