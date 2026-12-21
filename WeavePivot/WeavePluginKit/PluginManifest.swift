import Darwin
import Foundation

/// Canonical stable identifiers for WeavePivot's 11 built-in plugins (`ADR-016`, `ADR-022`, `ADR-033`, `ADR-034`).
/// Declared in `WeavePluginKit` so `App/` views, Settings, Menus, and Intents can gate on
/// plugin IDs without importing or referencing concrete `Plugins/*` types.
public enum BuiltInPluginID {
    public static let desk = "builtin.desk"
    public static let clipboard = "builtin.clipboard"
    public static let capture = "builtin.capture"
    public static let flow = "builtin.flow"
    public static let archiveConvert = "builtin.archiveConvert"
    public static let quickNote = "builtin.quicknote"
    public static let calendar = "builtin.calendar"
    public static let mediaControl = "builtin.media"
    public static let menuBar = "builtin.menubar"
    public static let zhiwei = "builtin.zhiwei"
    public static let translate = "builtin.translate"
}

/// Execution tier for a WeavePivot plugin (ADR-016, ADR-022, PLUGIN_ARCHITECTURE.md section 3).
public enum PluginTier: String, Codable, Sendable, CaseIterable {
    case builtInCore
    case extensionKit
    case jscScript
}

/// Trust provenance displayed in Settings -> Plugins & Permissions (ADR-022).
public enum PluginTrustLevel: String, Codable, Sendable, CaseIterable {
    case builtInCore
    case notarizedExtension
    case localDeveloper

    public var localizationKey: String {
        switch self {
        case .builtInCore: "plugin.trust.builtIn"
        case .notarizedExtension: "plugin.trust.notarized"
        case .localDeveloper: "plugin.trust.localDeveloper"
        }
    }
}

/// Functional category used for Settings grouping and future marketplace filtering (ADR-022).
public enum PluginCategory: String, Codable, Sendable, CaseIterable {
    case core
    case productivity
    case capture
    case automation
    case utilities
    case developer

    public var localizationKey: String {
        switch self {
        case .core: "plugin.category.core"
        case .productivity: "plugin.category.productivity"
        case .capture: "plugin.category.capture"
        case .automation: "plugin.category.automation"
        case .utilities: "plugin.category.utilities"
        case .developer: "plugin.category.developer"
        }
    }
}

/// Declarative activation triggers so idle/unused plugins stay dormant until needed (ADR-016 §7, ADR-022).
public enum PluginActivationEvent: Codable, Sendable, Hashable {
    case onLaunch
    case onCommand(String)
    case onStageVisible(String)
    case onAssetType(String)

    public var rawDescriptor: String {
        switch self {
        case .onLaunch: "onLaunch"
        case .onCommand(let id): "onCommand:\(id)"
        case .onStageVisible(let stage): "onStageVisible:\(stage)"
        case .onAssetType(let uti): "onAssetType:\(uti)"
        }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        if raw == "onLaunch" {
            self = .onLaunch
        } else if let suffix = raw.stripPrefix("onCommand:") {
            self = .onCommand(suffix)
        } else if let suffix = raw.stripPrefix("onStageVisible:") {
            self = .onStageVisible(suffix)
        } else if let suffix = raw.stripPrefix("onAssetType:") {
            self = .onAssetType(suffix)
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unknown activation event: \(raw)")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawDescriptor)
    }
}

private extension String {
    func stripPrefix(_ prefix: String) -> String? {
        guard hasPrefix(prefix) else { return nil }
        return String(dropFirst(prefix.count))
    }
}

/// System-level macOS TCC / OS permission classes mapped from `PluginCapability` (ADR-022).
public enum OSPermissionKind: String, Codable, Sendable, Hashable, CaseIterable, Identifiable {
    case pasteboardRead
    case accessibility
    case screenRecording
    case folderBookmark
    case calendars
    case automation

    public var id: String { rawValue }

    public var titleKey: String {
        switch self {
        case .pasteboardRead: "privacy.permission.pasteboard.title"
        case .accessibility: "privacy.permission.accessibility.title"
        case .screenRecording: "privacy.permission.screenRecording.title"
        case .folderBookmark: "privacy.permission.folderBookmark.title"
        case .calendars: "privacy.permission.calendars.title"
        case .automation: "privacy.permission.automation.title"
        }
    }

    public var descriptionKey: String {
        switch self {
        case .pasteboardRead: "privacy.permission.pasteboard.desc"
        case .accessibility: "privacy.permission.accessibility.desc"
        case .screenRecording: "privacy.permission.screenRecording.desc"
        case .folderBookmark: "privacy.permission.folderBookmark.desc"
        case .calendars: "privacy.permission.calendars.desc"
        case .automation: "privacy.permission.automation.desc"
        }
    }
}

public struct PluginSystemPermissionRequirement: Identifiable, Equatable, Sendable {
    public let permission: OSPermissionKind
    public let isOptional: Bool

    public var id: OSPermissionKind { permission }

    public init(permission: OSPermissionKind, isOptional: Bool) {
        self.permission = permission
        self.isOptional = isOptional
    }
}

/// Fine-grained capabilities a plugin may declare (PLUGIN_ARCHITECTURE.md section 3, ADR-022, ADR-026).
/// Outbound networking (`networkOutbound`) is strictly opt-in per plugin and remains OFF until the user grants it in Settings.
public enum PluginCapability: String, Codable, Sendable, Hashable, CaseIterable, Identifiable {
    case assetStoreReadWrite
    case pasteboardObserve
    case pasteboardWrite
    case accessibilityEventPost
    case screenCapture
    case localVision
    case localTranslation
    case externalFileBookmark
    case overlayPinWindow
    case hapticsAndShader
    case localProcessStatus
    case calendarRead
    case mediaAutomation
    case networkOutbound
    case locationRead

    public var id: String { rawValue }

    /// Optional macOS OS-level TCC permission required when this capability is exercised.
    public var requiredOSPermission: OSPermissionKind? {
        switch self {
        case .pasteboardObserve: .pasteboardRead
        case .accessibilityEventPost: .accessibility
        case .screenCapture: .screenRecording
        case .externalFileBookmark: .folderBookmark
        case .calendarRead: .calendars
        case .mediaAutomation: .automation
        case .assetStoreReadWrite, .pasteboardWrite, .localVision, .localTranslation,
             .overlayPinWindow, .hapticsAndShader, .localProcessStatus, .networkOutbound,
             .locationRead:
            nil
        }
    }

    public var localizationKey: String {
        switch self {
        case .assetStoreReadWrite: "plugin.capability.assetStore"
        case .pasteboardObserve: "plugin.capability.pasteboardObserve"
        case .pasteboardWrite: "plugin.capability.pasteboardWrite"
        case .accessibilityEventPost: "plugin.capability.accessibilityEventPost"
        case .screenCapture: "plugin.capability.screenCapture"
        case .localVision: "plugin.capability.localVision"
        case .localTranslation: "plugin.capability.localTranslation"
        case .externalFileBookmark: "plugin.capability.externalFileBookmark"
        case .overlayPinWindow: "plugin.capability.overlayPinWindow"
        case .hapticsAndShader: "plugin.capability.hapticsAndShader"
        case .localProcessStatus: "plugin.capability.localProcessStatus"
        case .calendarRead: "plugin.capability.calendarRead"
        case .mediaAutomation: "plugin.capability.mediaAutomation"
        case .networkOutbound: "plugin.capability.networkOutbound"
        case .locationRead: "plugin.capability.locationRead"
        }
    }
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
    case invalidMinMacOSVersion(String)
    case wildcardNetworkDomainRejected(String)
    case invalidNetworkDomain(String)
}

/// Static metadata manifest declared by every WeavePivot plugin (V2, backward-compatible with V1 JSON).
public struct PluginManifest: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let displayNameKey: String
    public let summaryKey: String?
    public let iconName: String?
    public let author: String
    public let category: PluginCategory
    public let license: String
    public let version: String
    public let minKernelVersion: String
    public let minMacOSVersion: String
    public let tier: PluginTier
    public let trustLevel: PluginTrustLevel
    public let requiredCapabilities: Set<PluginCapability>
    public let optionalCapabilities: Set<PluginCapability>
    public let networkPolicy: PluginNetworkPolicy?
    public let activationEvents: [PluginActivationEvent]
    public let canDisable: Bool

    public var allDeclaredCapabilities: Set<PluginCapability> {
        requiredCapabilities.union(optionalCapabilities)
    }

    /// True whenever the plugin declares `networkOutbound` or attaches a declarative `networkPolicy` (`ADR-026`).
    public var declaresNetworkCapability: Bool {
        allDeclaredCapabilities.contains(.networkOutbound) || networkPolicy != nil
    }

    /// Declared access needs, with required permissions listed first and repeated kinds shown once.
    public var systemPermissionRequirements: [PluginSystemPermissionRequirement] {
        let required = Set(requiredCapabilities.compactMap(\.requiredOSPermission))
        let optional = Set(optionalCapabilities.compactMap(\.requiredOSPermission)).subtracting(required)
        return OSPermissionKind.allCases.filter { required.contains($0) }.map {
            PluginSystemPermissionRequirement(permission: $0, isOptional: false)
        } + OSPermissionKind.allCases.filter { optional.contains($0) }.map {
            PluginSystemPermissionRequirement(permission: $0, isOptional: true)
        }
    }

    public init(
        id: String,
        displayNameKey: String,
        summaryKey: String? = nil,
        iconName: String? = nil,
        author: String = "Primordial Weave",
        category: PluginCategory = .productivity,
        license: String = "Proprietary",
        version: String,
        minKernelVersion: String,
        minMacOSVersion: String = "26.0.0",
        tier: PluginTier,
        trustLevel: PluginTrustLevel? = nil,
        requiredCapabilities: Set<PluginCapability>,
        optionalCapabilities: Set<PluginCapability> = [],
        networkPolicy: PluginNetworkPolicy? = nil,
        activationEvents: [PluginActivationEvent] = [.onLaunch],
        canDisable: Bool
    ) {
        self.id = id
        self.displayNameKey = displayNameKey
        self.summaryKey = summaryKey
        self.iconName = iconName
        self.author = author
        self.category = category
        self.license = license
        self.version = version
        self.minKernelVersion = minKernelVersion
        self.minMacOSVersion = minMacOSVersion
        self.tier = tier
        if tier == .builtInCore {
            self.trustLevel = trustLevel ?? .builtInCore
        } else if let trustLevel, trustLevel != .builtInCore {
            self.trustLevel = trustLevel
        } else {
            self.trustLevel = .localDeveloper
        }
        self.requiredCapabilities = requiredCapabilities
        self.optionalCapabilities = optionalCapabilities.subtracting(requiredCapabilities)
        self.networkPolicy = networkPolicy
        self.activationEvents = activationEvents
        self.canDisable = canDisable
    }

    enum CodingKeys: String, CodingKey {
        case id
        case displayNameKey
        case summaryKey
        case iconName
        case author
        case category
        case license
        case version
        case minKernelVersion
        case minMacOSVersion
        case tier
        case trustLevel
        case requiredCapabilities
        case optionalCapabilities
        case networkPolicy
        case activationEvents
        case canDisable
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let id = try container.decode(String.self, forKey: .id)
        let displayNameKey = try container.decode(String.self, forKey: .displayNameKey)
        let summaryKey = try container.decodeIfPresent(String.self, forKey: .summaryKey)
        let iconName = try container.decodeIfPresent(String.self, forKey: .iconName)
        let author = try container.decodeIfPresent(String.self, forKey: .author) ?? "Community"
        let category = try container.decodeIfPresent(PluginCategory.self, forKey: .category) ?? .utilities
        let license = try container.decodeIfPresent(String.self, forKey: .license) ?? "MIT"
        let version = try container.decode(String.self, forKey: .version)
        let minKernelVersion = try container.decode(String.self, forKey: .minKernelVersion)
        let minMacOSVersion = try container.decodeIfPresent(String.self, forKey: .minMacOSVersion) ?? "26.0.0"
        let tier = try container.decode(PluginTier.self, forKey: .tier)
        let decodedTrustLevel = try container.decodeIfPresent(PluginTrustLevel.self, forKey: .trustLevel)
        // Never allow an external manifest JSON to self-attest `.builtInCore` or `.notarizedExtension` (`P1-9`).
        let trustLevel: PluginTrustLevel? = (tier == .builtInCore) ? decodedTrustLevel : .localDeveloper
        let requiredCapabilities = try container.decodeIfPresent(Set<PluginCapability>.self, forKey: .requiredCapabilities) ?? []
        let optionalCapabilities = try container.decodeIfPresent(Set<PluginCapability>.self, forKey: .optionalCapabilities) ?? []
        let networkPolicy = try container.decodeIfPresent(PluginNetworkPolicy.self, forKey: .networkPolicy)
        let activationEvents = try container.decodeIfPresent([PluginActivationEvent].self, forKey: .activationEvents) ?? [.onLaunch]
        let canDisable = try container.decodeIfPresent(Bool.self, forKey: .canDisable) ?? true

        self.init(
            id: id,
            displayNameKey: displayNameKey,
            summaryKey: summaryKey,
            iconName: iconName,
            author: author,
            category: category,
            license: license,
            version: version,
            minKernelVersion: minKernelVersion,
            minMacOSVersion: minMacOSVersion,
            tier: tier,
            trustLevel: trustLevel,
            requiredCapabilities: requiredCapabilities,
            optionalCapabilities: optionalCapabilities,
            networkPolicy: networkPolicy,
            activationEvents: activationEvents,
            canDisable: canDisable
        )
    }

    public func validate() -> [ManifestValidationError] {
        var errors: [ManifestValidationError] = []
        let trimmedID = id.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedID.isEmpty {
            errors.append(.emptyPluginID)
        } else {
            let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-_")
            let segments = trimmedID.split(separator: ".", omittingEmptySubsequences: false)
            if id != trimmedID
                || segments.count < 2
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
        if SemanticVersion(parsing: minMacOSVersion) == nil {
            errors.append(.invalidMinMacOSVersion(minMacOSVersion))
        }
        if let networkPolicy {
            for declaration in networkPolicy.domains {
                if PluginNetworkPolicy.containsWildcard(declaration.host) {
                    errors.append(.wildcardNetworkDomainRejected(declaration.host))
                } else if PluginNetworkPolicy.normalizeDeclaredDomain(declaration.host) == nil {
                    errors.append(.invalidNetworkDomain(declaration.host))
                }
            }
        }
        return errors
    }
}

// MARK: - Local `.weaveplugin` Bundle Offline Validator (ADR-022)

public enum PluginPackageIssue: Equatable, Sendable {
    case notADirectory
    case invalidExtension(String)
    case symlinkRejected(String)
    case missingManifest
    case manifestTooLarge(Int)
    case manifestDecodeFailed(String)
    case manifestValidationFailed([ManifestValidationError])
    case reservedBuiltInTierRejected
    case incompatibleKernelVersion(required: SemanticVersion, current: SemanticVersion)
    case disallowedCapabilities(Set<PluginCapability>)
    case missingEntryPoint(String)
}

public struct PluginPackageValidationReport: Equatable, Sendable {
    public let bundleURL: URL
    public let manifest: PluginManifest?
    public let issues: [PluginPackageIssue]

    public var isValid: Bool { manifest != nil && issues.isEmpty }

    public init(bundleURL: URL, manifest: PluginManifest?, issues: [PluginPackageIssue]) {
        self.bundleURL = bundleURL
        self.manifest = manifest
        self.issues = issues
    }
}

/// Validates a local `.weaveplugin` directory bundle offline without executing untrusted code (ADR-006, ADR-022).
public enum PluginPackageValidator {
    public static let bundleExtension = "weaveplugin"
    public static let maxManifestBytes = 256 * 1024

    public static func validate(
        bundleURL: URL,
        currentKernelVersion: SemanticVersion,
        allowedCapabilitiesByTier: [PluginTier: Set<PluginCapability>]
    ) -> PluginPackageValidationReport {
        let fm = FileManager.default
        var issues: [PluginPackageIssue] = []

        if let values = try? bundleURL.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey]) {
            if values.isSymbolicLink == true {
                return PluginPackageValidationReport(
                    bundleURL: bundleURL,
                    manifest: nil,
                    issues: [.symlinkRejected(bundleURL.lastPathComponent)]
                )
            }
            if values.isDirectory != true {
                return PluginPackageValidationReport(
                    bundleURL: bundleURL,
                    manifest: nil,
                    issues: [.notADirectory]
                )
            }
        } else {
            return PluginPackageValidationReport(bundleURL: bundleURL, manifest: nil, issues: [.notADirectory])
        }

        if bundleURL.pathExtension.lowercased() != bundleExtension {
            issues.append(.invalidExtension(bundleURL.pathExtension))
        }

        if let bundleIssue = firstRecursiveBundleIssue(in: bundleURL, prefix: "", fm: fm) {
            issues.append(bundleIssue)
            return PluginPackageValidationReport(bundleURL: bundleURL, manifest: nil, issues: issues)
        }

        let manifestURL = bundleURL.appendingPathComponent("manifest.json", isDirectory: false)
        let manifest: PluginManifest
        switch readRegularFileNoFollow(at: manifestURL, maxBytes: maxManifestBytes) {
        case .missing:
            issues.append(.missingManifest)
            return PluginPackageValidationReport(bundleURL: bundleURL, manifest: nil, issues: issues)
        case .symlink:
            issues.append(.symlinkRejected("manifest.json"))
            return PluginPackageValidationReport(bundleURL: bundleURL, manifest: nil, issues: issues)
        case .tooLarge(let size):
            issues.append(.manifestTooLarge(size))
            return PluginPackageValidationReport(bundleURL: bundleURL, manifest: nil, issues: issues)
        case .failed(let message):
            issues.append(.manifestDecodeFailed(message))
            return PluginPackageValidationReport(bundleURL: bundleURL, manifest: nil, issues: issues)
        case .data(let data):
            do {
                manifest = try JSONDecoder().decode(PluginManifest.self, from: data)
            } catch {
                issues.append(.manifestDecodeFailed(error.localizedDescription))
                return PluginPackageValidationReport(bundleURL: bundleURL, manifest: nil, issues: issues)
            }
        }

        let fieldErrors = manifest.validate()
        if !fieldErrors.isEmpty {
            issues.append(.manifestValidationFailed(fieldErrors))
        }
        if manifest.tier == .builtInCore {
            issues.append(.reservedBuiltInTierRejected)
        }
        if let requiredKernel = SemanticVersion(parsing: manifest.minKernelVersion),
           requiredKernel > currentKernelVersion {
            issues.append(.incompatibleKernelVersion(required: requiredKernel, current: currentKernelVersion))
        }

        let allowed = allowedCapabilitiesByTier[manifest.tier] ?? []
        let disallowed = manifest.allDeclaredCapabilities.subtracting(allowed)
        if !disallowed.isEmpty {
            issues.append(.disallowedCapabilities(disallowed))
        }

        switch manifest.tier {
        case .jscScript:
            let entryURL = bundleURL.appendingPathComponent("index.js", isDirectory: false)
            if !fm.fileExists(atPath: entryURL.path) {
                issues.append(.missingEntryPoint("index.js"))
            } else if (try? entryURL.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true {
                issues.append(.symlinkRejected("index.js"))
            }
        case .extensionKit:
            let contents = (try? fm.contentsOfDirectory(atPath: bundleURL.path)) ?? []
            let hasAppex = contents.contains { $0.hasSuffix(".appex") }
            if !hasAppex {
                issues.append(.missingEntryPoint("*.appex"))
            }
        case .builtInCore:
            break
        }

        return PluginPackageValidationReport(bundleURL: bundleURL, manifest: manifest, issues: issues)
    }

    private enum NoFollowReadOutcome {
        case data(Data)
        case missing
        case symlink
        case tooLarge(Int)
        case failed(String)
    }

    private static func readRegularFileNoFollow(at url: URL, maxBytes: Int) -> NoFollowReadOutcome {
        let fd = Darwin.open(url.path, O_RDONLY | O_NOFOLLOW)
        if fd < 0 {
            let err = errno
            if err == ENOENT { return .missing }
            if err == ELOOP { return .symlink }
            return .failed("open failed (\(err))")
        }
        defer { Darwin.close(fd) }

        var info = stat()
        guard Darwin.fstat(fd, &info) == 0 else {
            return .failed("fstat failed (\(errno))")
        }
        guard (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG) else {
            return .symlink
        }
        if info.st_size > Int64(maxBytes) {
            return .tooLarge(Int(min(info.st_size, Int64(Int.max))))
        }

        var buffer = Data()
        var chunk = [UInt8](repeating: 0, count: 16 * 1024)
        while true {
            let n = Darwin.read(fd, &chunk, chunk.count)
            if n < 0 {
                if errno == EINTR { continue }
                return .failed("read failed (\(errno))")
            }
            if n == 0 { break }
            if buffer.count + n > maxBytes {
                return .tooLarge(buffer.count + n)
            }
            buffer.append(contentsOf: chunk[0..<n])
        }
        return .data(buffer)
    }

    /// Recursively checks a `.weaveplugin` directory for any symbolic links or unreadable entries (fail-closed).
    private static func firstRecursiveBundleIssue(
        in directory: URL,
        prefix: String,
        fm: FileManager
    ) -> PluginPackageIssue? {
        let names: [String]
        do {
            names = try fm.contentsOfDirectory(atPath: directory.path)
        } catch {
            let target = prefix.isEmpty ? directory.lastPathComponent : prefix
            return .manifestDecodeFailed("Unreadable bundle directory: \(target)")
        }
        for name in names.sorted() {
            let childURL = directory.appendingPathComponent(name, isDirectory: false)
            let relPath = prefix.isEmpty ? name : "\(prefix)/\(name)"
            var info = stat()
            guard Darwin.lstat(childURL.path, &info) == 0 else {
                return .manifestDecodeFailed("Unreadable bundle entry: \(relPath)")
            }
            let fileType = info.st_mode & mode_t(S_IFMT)
            if fileType == mode_t(S_IFLNK) {
                return .symlinkRejected(relPath)
            }
            if fileType == mode_t(S_IFDIR),
               let nested = firstRecursiveBundleIssue(in: childURL, prefix: relPath, fm: fm) {
                return nested
            }
        }
        return nil
    }
}
