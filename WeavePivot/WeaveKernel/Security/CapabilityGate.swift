import Foundation
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

/// Evaluates plugin capability declarations against per-tier policy (ADR-016, ADR-022).
///
/// Honest boundary (ADR-016 ruling 2026-11-24): for in-process `.builtInCore` plugins,
/// `CapabilityGate` is engineering discipline backed by unit tests and CI checks — it is
/// NOT an OS-level security sandbox. True process isolation belongs to out-of-process
/// `ExtensionKit` extensions.
public struct CapabilityPolicy: Sendable, Equatable {
    public let allowedByTier: [PluginTier: Set<PluginCapability>]

    public init(allowedByTier: [PluginTier: Set<PluginCapability>]) {
        self.allowedByTier = allowedByTier
    }

    public static let `default` = CapabilityPolicy(allowedByTier: [
        .builtInCore: Set(PluginCapability.allCases),
        .extensionKit: [
            .assetStoreReadWrite,
            .pasteboardWrite,
            .localVision,
            .localTranslation,
            .localProcessStatus,
            .networkOutbound,
            .locationRead,
        ],
        .jscScript: [
            .localProcessStatus,
            .networkOutbound,
            .locationRead,
        ],
    ])
}

public enum CapabilityGateDecision: Equatable, Sendable {
    case granted(Set<PluginCapability>)
    case denied(Set<PluginCapability>)
}

public struct CapabilityGateDetailedEvaluation: Equatable, Sendable {
    public let grantedRequired: Set<PluginCapability>
    public let grantedOptional: Set<PluginCapability>
    public let deniedRequired: Set<PluginCapability>
    public let deniedOptional: Set<PluginCapability>

    public var isAllowedToActivate: Bool { deniedRequired.isEmpty }
}

public enum CapabilityGateError: Error, Equatable, Sendable {
    case capabilityNotGranted(pluginID: String, capability: PluginCapability)
}

public struct CapabilityGate: Sendable, Equatable {
    public let policy: CapabilityPolicy

    public init(policy: CapabilityPolicy = .default) {
        self.policy = policy
    }

    public func evaluate(manifest: PluginManifest) -> CapabilityGateDecision {
        let detailed = evaluateDetailed(manifest: manifest)
        if detailed.isAllowedToActivate {
            return .granted(detailed.grantedRequired)
        }
        return .denied(detailed.deniedRequired)
    }

    public func evaluateDetailed(manifest: PluginManifest) -> CapabilityGateDetailedEvaluation {
        let allowed = policy.allowedByTier[manifest.tier] ?? []
        let deniedRequired = manifest.requiredCapabilities.subtracting(allowed)
        let grantedRequired = manifest.requiredCapabilities.intersection(allowed)
        let deniedOptional = manifest.optionalCapabilities.subtracting(allowed)
        let grantedOptional = manifest.optionalCapabilities.intersection(allowed)
        return CapabilityGateDetailedEvaluation(
            grantedRequired: grantedRequired,
            grantedOptional: grantedOptional,
            deniedRequired: deniedRequired,
            deniedOptional: deniedOptional
        )
    }

    public func require(_ capability: PluginCapability, in context: PluginContext) throws {
        guard context.hasCapability(capability) else {
            throw CapabilityGateError.capabilityNotGranted(pluginID: context.pluginID, capability: capability)
        }
    }
}
