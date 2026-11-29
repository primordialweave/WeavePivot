import Foundation
import UniformTypeIdentifiers

public enum PluginLifecycleState: Equatable, Sendable {
    case registered
    case activating
    case active
    case disabled
    case failed(String)

    public var isActive: Bool {
        if case .active = self { return true }
        return false
    }
}

public enum PluginRegistryError: Error, Equatable, Sendable {
    case invalidManifest([ManifestValidationError])
    case duplicatePluginID(String)
    case pluginNotFound(String)
    case pluginCannotBeDisabled(String)
    case capabilitiesDenied(pluginID: String, denied: Set<PluginCapability>)
    case incompatibleKernelVersion(pluginID: String, required: SemanticVersion, current: SemanticVersion)
    case activationFailed(pluginID: String, reason: String)
}

public struct PluginSnapshot: Equatable, Sendable, Identifiable {
    public let manifest: PluginManifest
    public let state: PluginLifecycleState
    public let contributionPoints: Set<PluginContributionPoint>
    public let grantedCapabilities: Set<PluginCapability>

    public var id: String { manifest.id }

    public init(
        manifest: PluginManifest,
        state: PluginLifecycleState,
        contributionPoints: Set<PluginContributionPoint>,
        grantedCapabilities: Set<PluginCapability>
    ) {
        self.manifest = manifest
        self.state = state
        self.contributionPoints = contributionPoints
        self.grantedCapabilities = grantedCapabilities
    }
}

/// Microkernel plugin lifecycle manager enforcing zero-cost deactivation (ADR-016).
/// Depends strictly on `WeavePluginKit` protocols — never imports concrete plugins.
public actor PluginRegistry {
    private struct Entry {
        let plugin: any WeavePlugin
        let contributionPoints: Set<PluginContributionPoint>
        var state: PluginLifecycleState
        var grantedCapabilities: Set<PluginCapability>
    }

    private enum LifecycleRequest: Sendable {
        case activate(onlyIfEnabled: Bool)
        case deactivate(markDisabled: Bool, onlyIfActive: Bool)
    }

    private struct LifecycleOperation {
        let token: UUID
        let task: Task<Void, Error>
    }

    public let kernelVersion: SemanticVersion
    private let capabilityGate: CapabilityGate
    private var order: [String] = []
    private var entries: [String: Entry] = [:]
    private var lifecycleOperations: [String: LifecycleOperation] = [:]

    public init(
        kernelVersion: SemanticVersion = SemanticVersion(major: 0, minor: 1, patch: 0),
        capabilityGate: CapabilityGate = CapabilityGate()
    ) {
        self.kernelVersion = kernelVersion
        self.capabilityGate = capabilityGate
    }

    public func register(_ plugin: any WeavePlugin) throws {
        let manifest = plugin.manifest
        let validationErrors = manifest.validate()
        if !validationErrors.isEmpty {
            throw PluginRegistryError.invalidManifest(validationErrors)
        }
        guard entries[manifest.id] == nil else {
            throw PluginRegistryError.duplicatePluginID(manifest.id)
        }
        if let required = SemanticVersion(parsing: manifest.minKernelVersion), required > kernelVersion {
            throw PluginRegistryError.incompatibleKernelVersion(
                pluginID: manifest.id,
                required: required,
                current: kernelVersion
            )
        }

        entries[manifest.id] = Entry(
            plugin: plugin,
            contributionPoints: Self.detectContributionPoints(for: plugin),
            state: .registered,
            grantedCapabilities: []
        )
        order.append(manifest.id)
    }

    public func activate(id: String) async throws {
        try await performLifecycle(.activate(onlyIfEnabled: false), for: id)
    }

    public func deactivate(id: String, markDisabled: Bool = false) async throws {
        try await performLifecycle(.deactivate(markDisabled: markDisabled, onlyIfActive: false), for: id)
    }

    /// Lifecycle requests for one plugin run in order even when its methods suspend.
    /// Different plugins can still start or stop independently.
    private func performLifecycle(_ request: LifecycleRequest, for id: String) async throws {
        guard let entry = entries[id] else {
            throw PluginRegistryError.pluginNotFound(id)
        }
        if case .deactivate(markDisabled: true, onlyIfActive: _) = request, !entry.plugin.manifest.canDisable {
            throw PluginRegistryError.pluginCannotBeDisabled(id)
        }
        let preceding = lifecycleOperations[id]?.task
        let token = UUID()
        let task = Task { [weak self] in
            _ = try? await preceding?.value
            guard let self else { return }
            switch request {
            case .activate(let onlyIfEnabled):
                try await self.activateNow(id: id, onlyIfEnabled: onlyIfEnabled)
            case .deactivate(let markDisabled, let onlyIfActive):
                await self.deactivateNow(id: id, markDisabled: markDisabled, onlyIfActive: onlyIfActive)
            }
        }
        lifecycleOperations[id] = LifecycleOperation(token: token, task: task)
        defer {
            if lifecycleOperations[id]?.token == token {
                lifecycleOperations.removeValue(forKey: id)
            }
        }
        try await task.value
    }

    private func activateNow(id: String, onlyIfEnabled: Bool) async throws {
        guard var entry = entries[id] else { return }
        if entry.state.isActive || (onlyIfEnabled && entry.state == .disabled) {
            return
        }

        let granted: Set<PluginCapability>
        switch capabilityGate.evaluate(manifest: entry.plugin.manifest) {
        case .granted(let capabilities):
            granted = capabilities
        case .denied(let denied):
            entry.state = .failed("capabilities_denied")
            entry.grantedCapabilities = []
            entries[id] = entry
            throw PluginRegistryError.capabilitiesDenied(pluginID: id, denied: denied)
        }

        entry.state = .activating
        entry.grantedCapabilities = granted
        entries[id] = entry

        let context = PluginContext(
            pluginID: id,
            grantedCapabilities: granted,
            kernelVersion: kernelVersion
        )

        do {
            try await entry.plugin.activate(context: context)
        } catch {
            let reason = String(describing: error)
            entry.state = .failed(reason)
            entry.grantedCapabilities = []
            entries[id] = entry
            throw PluginRegistryError.activationFailed(pluginID: id, reason: reason)
        }
        entry.state = .active
        entries[id] = entry
    }

    private func deactivateNow(id: String, markDisabled: Bool, onlyIfActive: Bool) async {
        guard var entry = entries[id], !onlyIfActive || entry.state.isActive else { return }
        let wasActive = entry.state.isActive
        entry.state = markDisabled ? .disabled : .registered
        entry.grantedCapabilities = []
        entries[id] = entry
        if wasActive {
            await entry.plugin.deactivate()
        }
    }

    public func setEnabled(_ enabled: Bool, id: String) async throws {
        if enabled {
            try await activate(id: id)
        } else {
            try await deactivate(id: id, markDisabled: true)
        }
    }

    /// Activates all registered non-disabled plugins independently so a single plugin failure
    /// never prevents other plugins from starting. Returns failed plugin IDs and reasons.
    @discardableResult
    public func activateAllEnabled() async -> [String: String] {
        var failures: [String: String] = [:]
        for id in order {
            do {
                try await performLifecycle(.activate(onlyIfEnabled: true), for: id)
            } catch {
                failures[id] = String(describing: error)
            }
        }
        return failures
    }

    /// Clean shutdown: deactivates all active/activating plugins in reverse registration order.
    public func deactivateAll() async {
        for id in order.reversed() {
            try? await performLifecycle(.deactivate(markDisabled: false, onlyIfActive: true), for: id)
        }
    }

    public func snapshots() -> [PluginSnapshot] {
        order.compactMap { snapshot(id: $0) }
    }

    public func snapshot(id: String) -> PluginSnapshot? {
        guard let entry = entries[id] else { return nil }
        return PluginSnapshot(
            manifest: entry.plugin.manifest,
            state: entry.state,
            contributionPoints: entry.contributionPoints,
            grantedCapabilities: entry.grantedCapabilities
        )
    }

    public func activeSidebarItems() -> [HubSidebarDescriptor] {
        order.compactMap { id -> HubSidebarDescriptor? in
            guard let entry = entries[id], entry.state.isActive,
                  let contributor = entry.plugin as? any HubSidebarContributing else { return nil }
            return contributor.sidebarItem
        }.sorted { lhs, rhs in
            if lhs.order != rhs.order { return lhs.order < rhs.order }
            return lhs.id < rhs.id
        }
    }

    public func activeQuickCommands() -> [QuickCommandDescriptor] {
        order.flatMap { id -> [QuickCommandDescriptor] in
            guard let entry = entries[id], entry.state.isActive,
                  let contributor = entry.plugin as? any QuickCommandContributing else { return [] }
            return contributor.quickCommands
        }
    }

    public func activeDeskContextActions(for type: UTType) -> [DeskContextActionDescriptor] {
        order.flatMap { id -> [DeskContextActionDescriptor] in
            guard let entry = entries[id], entry.state.isActive,
                  let contributor = entry.plugin as? any DeskContextContributing else { return [] }
            return contributor.deskContextActions.filter { $0.supports(type) }
        }
    }

    private static func detectContributionPoints(for plugin: any WeavePlugin) -> Set<PluginContributionPoint> {
        var points: Set<PluginContributionPoint> = []
        if plugin is any IslandWingContributing { points.insert(.islandWing) }
        if plugin is any IslandPanelContributing { points.insert(.islandPanel) }
        if plugin is any HubSidebarContributing { points.insert(.hubSidebar) }
        if plugin is any DeskContextContributing { points.insert(.deskContext) }
        if plugin is any FlowStepContributing { points.insert(.flowStep) }
        if plugin is any QuickCommandContributing { points.insert(.quickCommand) }
        return points
    }
}
