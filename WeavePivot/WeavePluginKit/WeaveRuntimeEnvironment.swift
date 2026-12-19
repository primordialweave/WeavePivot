import Foundation

/// Runtime distribution variant resolved from the running app's Bundle Identifier.
///
/// Production (`com.willxue.pw.weavepivot`) and local development (`com.willxue.pw.weavepivot.dev`)
/// stay strictly isolated across macOS TCC grants, LaunchServices registrations, Keychain namespaces,
/// `Application Support` data directories, caches, temporary staging folders, and local agent sockets.
public enum WeaveAppVariant: String, Sendable, Equatable {
    case production
    case dev
}

/// Single source of truth for runtime variant detection and isolated managed storage paths.
public enum WeaveRuntimeEnvironment {
    public static let productionBundleIdentifier = "com.willxue.pw.weavepivot"
    public static let devBundleIdentifier = "com.willxue.pw.weavepivot.dev"
    public static let productionWorkerBundleIdentifier = "com.willxue.pw.weavepivot.jscworker"
    public static let devWorkerBundleIdentifier = "com.willxue.pw.weavepivot.dev.jscworker"

    public static let productionDataDirectoryName = "WeavePivot"
    public static let devDataDirectoryName = "WeavePivot Dev"
    public static let dataDirectoryOverrideEnvironmentKey = "WEAVE_DATA_DIR"

    public static let productionKeychainServicePrefix = "com.primordialweave.WeavePivot.plugin-secret"
    public static let devKeychainServicePrefix = "com.primordialweave.WeavePivot.dev.plugin-secret"

    /// Resolves the app variant from a bundle identifier.
    /// Any identifier matching `devBundleIdentifier` or ending with `.dev` resolves to `.dev`.
    public static func variant(forBundleIdentifier bundleID: String?) -> WeaveAppVariant {
        guard let normalized = bundleID?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !normalized.isEmpty else {
            return .production
        }
        if normalized == devBundleIdentifier || normalized.hasSuffix(".dev") {
            return .dev
        }
        return .production
    }

    public static var currentVariant: WeaveAppVariant {
        variant(forBundleIdentifier: Bundle.main.bundleIdentifier)
    }

    public static var isDevVariant: Bool {
        currentVariant == .dev
    }

    /// Returns `true` for either the production or local Dev WeavePivot bundle identifier.
    public static func isWeavePivotBundleIdentifier(_ bundleID: String?) -> Bool {
        guard let normalized = bundleID?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() else {
            return false
        }
        return normalized == productionBundleIdentifier || normalized == devBundleIdentifier
    }

    public static func dataDirectoryName(for variant: WeaveAppVariant = currentVariant) -> String {
        switch variant {
        case .production: productionDataDirectoryName
        case .dev: devDataDirectoryName
        }
    }

    /// Returns the managed Application Support root for the given variant.
    /// Honors an explicit absolute `WEAVE_DATA_DIR` environment override when provided.
    public static func applicationSupportDirectoryURL(
        variant: WeaveAppVariant = currentVariant,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        baseDirectory: URL? = nil
    ) -> URL {
        if let override = environment[dataDirectoryOverrideEnvironmentKey]?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !override.isEmpty,
           override.hasPrefix("/") {
            return URL(fileURLWithPath: override, isDirectory: true).standardizedFileURL
        }
        let appSupport = baseDirectory
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        return appSupport.appendingPathComponent(dataDirectoryName(for: variant), isDirectory: true)
    }

    /// Returns the managed Caches root for the given variant.
    public static func cachesDirectoryURL(
        variant: WeaveAppVariant = currentVariant,
        baseDirectory: URL? = nil
    ) -> URL {
        let caches = baseDirectory
            ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        return caches.appendingPathComponent(dataDirectoryName(for: variant), isDirectory: true)
    }

    /// Returns the isolated Keychain service prefix for plugin secrets.
    public static func keychainServicePrefix(variant: WeaveAppVariant = currentVariant) -> String {
        switch variant {
        case .production: productionKeychainServicePrefix
        case .dev: devKeychainServicePrefix
        }
    }

    /// Returns a variant-scoped subdirectory name under `NSTemporaryDirectory()` for staging/temp artifacts.
    public static func temporarySubdirectoryName(
        _ suffix: String,
        variant: WeaveAppVariant = currentVariant
    ) -> String {
        let prefix = variant == .dev ? "WeavePivotDev" : "WeavePivot"
        return "\(prefix)-\(suffix)"
    }

    /// Returns the fallback directory name for the Zhiwei coding-agent AF_UNIX socket when the
    /// primary Application Support path exceeds `sockaddr_un.sun_path` limits.
    public static func agentSocketFallbackDirectoryName(
        variant: WeaveAppVariant = currentVariant
    ) -> String {
        switch variant {
        case .production: "wp-agent"
        case .dev: "wp-agent-dev"
        }
    }
}
