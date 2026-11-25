import Foundation

/// Execution tier for a WeavePivot plugin (ADR-016, PLUGIN_ARCHITECTURE.md section 3).
public enum PluginTier: String, Codable, Sendable, CaseIterable {
    case builtInCore
    case extensionKit
    case jscScript
}

/// Fine-grained capabilities a plugin may declare (PLUGIN_ARCHITECTURE.md section 3).
/// Intentionally omits any network capability by default (ADR-006 local-first privacy contract).
public enum PluginCapability: String, Codable, Sendable, Hashable, CaseIterable {
    case assetStoreReadWrite
    case pasteboardObserve
    case pasteboardWrite
    case screenCapture
    case localVision
    case localTranslation
    case externalFileBookmark
    case overlayPinWindow
    case hapticsAndShader
    case localProcessStatus
}

/// Semantic version triple (`major.minor.patch`) used for kernel compatibility checks.
public struct SemanticVersion: Codable, Sendable, Equatable, Comparable, CustomStringConvertible {
    public let major: Int
    public let minor: Int
    public let patch: Int

    public init?(parsing raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3,
              let major = Int(parts[0]), major >= 0,
              let minor = Int(parts[1]), minor >= 0,
              let patch = Int(parts[2]), patch >= 0 else {
            return nil
        }
        self.major = major
        self.minor = minor
        self.patch = patch
    }

    public init(major: Int, minor: Int, patch: Int) {
        self.major = max(0, major)
        self.minor = max(0, minor)
        self.patch = max(0, patch)
    }

    public var description: String { "\(major).\(minor).\(patch)" }

    public static func < (lhs: SemanticVersion, rhs: SemanticVersion) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        return lhs.patch < rhs.patch
    }
}

public enum ManifestValidationError: Error, Equatable, Sendable {
    case emptyPluginID
    case invalidPluginIDFormat(String)
    case emptyDisplayNameKey
    case invalidVersion(String)
    case invalidMinKernelVersion(String)
}

/// Static metadata manifest declared by every WeavePivot plugin.
public struct PluginManifest: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let displayNameKey: String
    public let version: String
    public let minKernelVersion: String
    public let tier: PluginTier
    public let requiredCapabilities: Set<PluginCapability>
    public let canDisable: Bool

    public init(
        id: String,
        displayNameKey: String,
        version: String,
        minKernelVersion: String,
        tier: PluginTier,
        requiredCapabilities: Set<PluginCapability>,
        canDisable: Bool
    ) {
        self.id = id
        self.displayNameKey = displayNameKey
        self.version = version
        self.minKernelVersion = minKernelVersion
        self.tier = tier
        self.requiredCapabilities = requiredCapabilities
        self.canDisable = canDisable
    }

    public func validate() -> [ManifestValidationError] {
        var errors: [ManifestValidationError] = []
        let trimmedID = id.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedID.isEmpty {
            errors.append(.emptyPluginID)
        } else {
            let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-_")
            let segments = trimmedID.split(separator: ".", omittingEmptySubsequences: false)
            if segments.count < 2
                || segments.contains(where: { $0.isEmpty })
                || trimmedID.unicodeScalars.contains(where: { !allowed.contains($0) }) {
                errors.append(.invalidPluginIDFormat(id))
            }
        }
        if displayNameKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            errors.append(.emptyDisplayNameKey)
        }
        if SemanticVersion(parsing: version) == nil {
            errors.append(.invalidVersion(version))
        }
        if SemanticVersion(parsing: minKernelVersion) == nil {
            errors.append(.invalidMinKernelVersion(minKernelVersion))
        }
        return errors
    }
}
