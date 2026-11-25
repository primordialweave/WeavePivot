import Foundation

/// Evaluates plugin capability declarations against per-tier policy (ADR-016).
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
        ],
        .jscScript: [
            .localProcessStatus,
        ],
    ])
}

public enum CapabilityGateDecision: Equatable, Sendable {
    case granted(Set<PluginCapability>)
    case denied(Set<PluginCapability>)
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
        let allowed = policy.allowedByTier[manifest.tier] ?? []
        let disallowed = manifest.requiredCapabilities.subtracting(allowed)
        if disallowed.isEmpty {
            return .granted(manifest.requiredCapabilities)
        }
        return .denied(disallowed)
    }

    public func require(_ capability: PluginCapability, in context: PluginContext) throws {
        guard context.hasCapability(capability) else {
            throw CapabilityGateError.capabilityNotGranted(pluginID: context.pluginID, capability: capability)
        }
    }
}
