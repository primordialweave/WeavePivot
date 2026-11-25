import Foundation
import UniformTypeIdentifiers

/// The six standard plugin contribution points (PLUGIN_ARCHITECTURE.md section 3).
public enum PluginContributionPoint: String, Codable, Sendable, Hashable, CaseIterable {
    case islandWing
    case islandPanel
    case hubSidebar
    case deskContext
    case flowStep
    case quickCommand
}

/// Minimal runtime context handed to a plugin upon activation.
/// Intentionally neutral regarding unapproved broker proposals (ADR-016 ruling 2026-11-24).
public struct PluginContext: Sendable, Equatable {
    public let pluginID: String
    public let grantedCapabilities: Set<PluginCapability>
    public let kernelVersion: SemanticVersion

    public init(
        pluginID: String,
        grantedCapabilities: Set<PluginCapability>,
        kernelVersion: SemanticVersion
    ) {
        self.pluginID = pluginID
        self.grantedCapabilities = grantedCapabilities
        self.kernelVersion = kernelVersion
    }

    public func hasCapability(_ capability: PluginCapability) -> Bool {
        grantedCapabilities.contains(capability)
    }
}

/// Root lifecycle contract implemented by every WeavePivot plugin (ADR-016).
public protocol WeavePlugin: AnyObject, Sendable {
    var manifest: PluginManifest { get }
    func activate(context: PluginContext) async throws
    /// Must cancel all owned background tasks and observers so disabled plugins incur 0% CPU.
    func deactivate() async
}

// MARK: - Contribution Point Descriptors & Trait Protocols

public struct QuickCommandDescriptor: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let titleKey: String
    public let iconSystemName: String

    public init(id: String, titleKey: String, iconSystemName: String) {
        self.id = id
        self.titleKey = titleKey
        self.iconSystemName = iconSystemName
    }
}

public struct DeskContextActionDescriptor: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let titleKey: String
    public let supportedTypeIdentifiers: [String]
    public let iconSystemName: String

    public init(
        id: String,
        titleKey: String,
        supportedTypeIdentifiers: [String],
        iconSystemName: String
    ) {
        self.id = id
        self.titleKey = titleKey
        self.supportedTypeIdentifiers = supportedTypeIdentifiers
        self.iconSystemName = iconSystemName
    }

    /// True if `type` conforms to any declared `supportedTypeIdentifiers`.
    public func supports(_ type: UTType) -> Bool {
        supportedTypeIdentifiers.contains { identifier in
            guard let supported = UTType(identifier) else { return false }
            return type.conforms(to: supported)
        }
    }
}

public struct HubSidebarDescriptor: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let titleKey: String
    public let iconName: String
    public let order: Int

    public init(id: String, titleKey: String, iconName: String, order: Int) {
        self.id = id
        self.titleKey = titleKey
        self.iconName = iconName
        self.order = order
    }
}

public struct FlowStepDescriptor: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let titleKey: String
    public let inputTypeIdentifiers: [String]
    public let outputTypeIdentifiers: [String]

    public init(
        id: String,
        titleKey: String,
        inputTypeIdentifiers: [String],
        outputTypeIdentifiers: [String]
    ) {
        self.id = id
        self.titleKey = titleKey
        self.inputTypeIdentifiers = inputTypeIdentifiers
        self.outputTypeIdentifiers = outputTypeIdentifiers
    }
}

public protocol IslandWingContributing: WeavePlugin {
    var islandWingSlotID: String { get }
}

public protocol IslandPanelContributing: WeavePlugin {
    var acceptedDropTypeIdentifiers: [String] { get }
}

public protocol HubSidebarContributing: WeavePlugin {
    var sidebarItem: HubSidebarDescriptor { get }
}

public protocol DeskContextContributing: WeavePlugin {
    var deskContextActions: [DeskContextActionDescriptor] { get }
}

public protocol FlowStepContributing: WeavePlugin {
    var flowSteps: [FlowStepDescriptor] { get }
}

public protocol QuickCommandContributing: WeavePlugin {
    var quickCommands: [QuickCommandDescriptor] { get }
}
