import Foundation
import UniformTypeIdentifiers

/// Standard plugin contribution points (PLUGIN_ARCHITECTURE.md section 3, ADR-022).
public enum PluginContributionPoint: String, Codable, Sendable, Hashable, CaseIterable {
    case islandWing
    case islandPanel
    case hubSidebar
    case deskContext
    case flowStep
    case quickCommand
    case shortcuts
    case settings
    case workspaceSearch
    case toolboxTool
    case assetTransform
    case contextSuggestion
    case menuBar
    case controlCenter
    case clipboardPolicy
    case diagnostic
    case deepLink
}

/// Runtime context handed to a plugin upon activation.
/// Carries capability-gated `PluginContextServices` when wired by the kernel/host (`PLUGIN_ARCHITECTURE.md §6`).
public struct PluginContext: Sendable, Equatable {
    public let pluginID: String
    public let grantedCapabilities: Set<PluginCapability>
    public let optionalGrantedCapabilities: Set<PluginCapability>
    public let kernelVersion: SemanticVersion
    public let services: PluginContextServices?

    public init(
        pluginID: String,
        grantedCapabilities: Set<PluginCapability>,
        optionalGrantedCapabilities: Set<PluginCapability> = [],
        kernelVersion: SemanticVersion,
        services: PluginContextServices? = nil
    ) {
        self.pluginID = pluginID
        self.grantedCapabilities = grantedCapabilities
        self.optionalGrantedCapabilities = optionalGrantedCapabilities
        self.kernelVersion = kernelVersion
        self.services = services
    }

    public func hasCapability(_ capability: PluginCapability) -> Bool {
        grantedCapabilities.contains(capability) || optionalGrantedCapabilities.contains(capability)
    }

    public static func == (lhs: PluginContext, rhs: PluginContext) -> Bool {
        lhs.pluginID == rhs.pluginID
            && lhs.grantedCapabilities == rhs.grantedCapabilities
            && lhs.optionalGrantedCapabilities == rhs.optionalGrantedCapabilities
            && lhs.kernelVersion == rhs.kernelVersion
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

/// Semantic category grouping Flow operators in the step picker (`ADR-023`, `FLOW-P1-01`).
public enum FlowOperatorCategory: String, CaseIterable, Codable, Sendable, Hashable, Identifiable {
    case imageMedia
    case document
    case textClean
    case devData
    case automation
    case plugin

    public var id: String { rawValue }

    public var localizationKey: String {
        switch self {
        case .imageMedia: "flow.category.imageMedia"
        case .document: "flow.category.document"
        case .textClean: "flow.category.textClean"
        case .devData: "flow.category.devData"
        case .automation: "flow.category.automation"
        case .plugin: "flow.category.plugin"
        }
    }
}

public struct FlowStepDescriptor: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let titleKey: String
    public let inputTypeIdentifiers: [String]
    public let outputTypeIdentifiers: [String]
    public let iconName: String
    public let parameters: [PluginSettingField]
    public let category: FlowOperatorCategory
    public let supportsPerItemConcurrency: Bool
    public let keywords: String

    public init(
        id: String,
        titleKey: String,
        inputTypeIdentifiers: [String],
        outputTypeIdentifiers: [String],
        iconName: String = "plugins",
        parameters: [PluginSettingField] = [],
        category: FlowOperatorCategory = .plugin,
        supportsPerItemConcurrency: Bool = false,
        keywords: String = ""
    ) {
        self.id = id
        self.titleKey = titleKey
        self.inputTypeIdentifiers = inputTypeIdentifiers
        self.outputTypeIdentifiers = outputTypeIdentifiers
        self.iconName = iconName
        self.parameters = parameters
        self.category = category
        self.supportsPerItemConcurrency = supportsPerItemConcurrency
        self.keywords = keywords
    }

    enum CodingKeys: String, CodingKey {
        case id, titleKey, inputTypeIdentifiers, outputTypeIdentifiers, iconName, parameters
        case category, supportsPerItemConcurrency, keywords
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(String.self, forKey: .id)
        self.titleKey = try container.decode(String.self, forKey: .titleKey)
        self.inputTypeIdentifiers = try container.decodeIfPresent([String].self, forKey: .inputTypeIdentifiers) ?? []
        self.outputTypeIdentifiers = try container.decodeIfPresent([String].self, forKey: .outputTypeIdentifiers) ?? []
        self.iconName = try container.decodeIfPresent(String.self, forKey: .iconName) ?? "plugins"
        self.parameters = try container.decodeIfPresent([PluginSettingField].self, forKey: .parameters) ?? []
        self.category = try container.decodeIfPresent(FlowOperatorCategory.self, forKey: .category) ?? .plugin
        self.supportsPerItemConcurrency = try container.decodeIfPresent(Bool.self, forKey: .supportsPerItemConcurrency) ?? false
        self.keywords = try container.decodeIfPresent(String.self, forKey: .keywords) ?? ""
    }

    /// Maps declared `inputTypeIdentifiers` into compatible `AssetKind` values via `UTType` conformance (`FLOW-P1-02`).
    public var acceptedInputKinds: Set<AssetKind> {
        Self.resolveKinds(from: inputTypeIdentifiers)
    }

    /// Maps declared `outputTypeIdentifiers` into resulting `AssetKind` values given incoming kinds (`FLOW-P1-02`).
    public func resolvedOutputKinds(given inputKinds: Set<AssetKind>) -> Set<AssetKind> {
        if outputTypeIdentifiers.isEmpty {
            return inputKinds
        }
        let mapped = Self.resolveKinds(from: outputTypeIdentifiers)
        return mapped.isEmpty ? inputKinds : mapped
    }

    public static func resolveKinds(from identifiers: [String]) -> Set<AssetKind> {
        guard !identifiers.isEmpty else { return Set(AssetKind.allCases) }
        var kinds: Set<AssetKind> = []
        for raw in identifiers {
            let lowered = raw.lowercased()
            if lowered == "public.item" || lowered == "public.data" || lowered == "public.content" {
                return Set(AssetKind.allCases)
            }
            guard let ut = UTType(raw) else { continue }
            if ut.conforms(to: .image) {
                kinds.insert(.image)
            } else if ut.conforms(to: .url) {
                kinds.insert(.link)
            } else if ut.conforms(to: .text) || ut.conforms(to: .plainText) || ut.conforms(to: .json) || ut.conforms(to: .sourceCode) {
                kinds.insert(.text)
            } else {
                kinds.insert(.file)
            }
        }
        return kinds.isEmpty ? Set(AssetKind.allCases) : kinds
    }
}

// MARK: - Shortcut Contribution Contract (ADR-022)

public enum PluginShortcutScope: String, Codable, Sendable, Hashable {
    case global
    case island
    case hub
}

/// Platform-neutral shortcut descriptor declared by kernel or plugins.
/// Third-party extensions should leave default key/modifiers `nil` to avoid hijacking existing bindings.
public struct PluginShortcutDescriptor: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let ownerPluginID: String
    public let titleKey: String
    public let scope: PluginShortcutScope
    public let defaultKeyCode: UInt32?
    public let defaultModifiersRawValue: UInt32?
    public let suggestedAlternativeKeyCode: UInt32?
    public let suggestedAlternativeModifiersRawValue: UInt32?

    public init(
        id: String,
        ownerPluginID: String,
        titleKey: String,
        scope: PluginShortcutScope = .global,
        defaultKeyCode: UInt32? = nil,
        defaultModifiersRawValue: UInt32? = nil,
        suggestedAlternativeKeyCode: UInt32? = nil,
        suggestedAlternativeModifiersRawValue: UInt32? = nil
    ) {
        self.id = id
        self.ownerPluginID = ownerPluginID
        self.titleKey = titleKey
        self.scope = scope
        self.defaultKeyCode = defaultKeyCode
        self.defaultModifiersRawValue = defaultModifiersRawValue
        self.suggestedAlternativeKeyCode = suggestedAlternativeKeyCode
        self.suggestedAlternativeModifiersRawValue = suggestedAlternativeModifiersRawValue
    }
}

// MARK: - Dual-Track Declarative & Built-In Settings Contract (ADR-022)

public enum PluginSettingValue: Codable, Sendable, Equatable {
    case bool(Bool)
    case string(String)
    case integer(Int)
    case double(Double)
    case stringList([String])

    public var boolValue: Bool? {
        if case .bool(let v) = self { return v }
        return nil
    }

    public var stringValue: String? {
        if case .string(let v) = self { return v }
        return nil
    }

    public var intValue: Int? {
        switch self {
        case .integer(let v): v
        case .double(let d): Int(d.rounded())
        case .string(let s): Int(s)
        default: nil
        }
    }

    public var doubleValue: Double? {
        switch self {
        case .double(let d): d
        case .integer(let i): Double(i)
        case .string(let s): Double(s)
        default: nil
        }
    }

    public var stringListValue: [String]? {
        if case .stringList(let list) = self { return list }
        return nil
    }
}

public struct PluginSettingOption: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let titleKey: String

    public init(id: String, titleKey: String) {
        self.id = id
        self.titleKey = titleKey
    }
}

public enum PluginSettingControl: Codable, Sendable, Equatable {
    case toggle(defaultValue: Bool)
    case segmented(options: [PluginSettingOption], defaultOptionID: String)
    case dropdown(options: [PluginSettingOption], defaultOptionID: String)
    case text(placeholderKey: String, defaultValue: String, monospaced: Bool)
    case slider(min: Double, max: Double, step: Double, unit: String, defaultValue: Double)
    case multiSelect(options: [PluginSettingOption], defaultOptionIDs: [String])
    case folderPicker(placeholderKey: String)
    case templateText(placeholderKey: String, defaultValue: String, tokens: [String])
    case permissionLink(permission: OSPermissionKind)
    case secret(placeholderKey: String)
}

public struct PluginSettingVisibilityCondition: Codable, Sendable, Equatable {
    public let fieldID: String
    public let matchingValues: [String]

    public init(fieldID: String, matchingValues: [String]) {
        self.fieldID = fieldID
        self.matchingValues = matchingValues
    }
}

public struct PluginSettingField: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let titleKey: String
    public let control: PluginSettingControl
    public let requiresCapability: PluginCapability?
    public let visibleWhen: PluginSettingVisibilityCondition?

    public init(
        id: String,
        titleKey: String,
        control: PluginSettingControl,
        requiresCapability: PluginCapability? = nil,
        visibleWhen: PluginSettingVisibilityCondition? = nil
    ) {
        self.id = id
        self.titleKey = titleKey
        self.control = control
        self.requiresCapability = requiresCapability
        self.visibleWhen = visibleWhen
    }
}

public struct PluginSettingSection: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let titleKey: String
    public let fields: [PluginSettingField]

    public init(id: String, titleKey: String, fields: [PluginSettingField]) {
        self.id = id
        self.titleKey = titleKey
        self.fields = fields
    }
}

public struct PluginSettingsSchema: Codable, Sendable, Equatable {
    public let schemaVersion: Int
    public let sections: [PluginSettingSection]

    public init(schemaVersion: Int = 1, sections: [PluginSettingSection]) {
        self.schemaVersion = schemaVersion
        self.sections = sections
    }
}

public enum PluginSettingsPresentation: Codable, Sendable, Equatable {
    case declarative(PluginSettingsSchema)
    case builtInCustom
}

public struct PluginSettingsDescriptor: Codable, Sendable, Equatable, Identifiable {
    public let pluginID: String
    public let titleKey: String
    public let iconName: String
    public let order: Int
    public let presentation: PluginSettingsPresentation

    public var id: String { pluginID }

    public init(
        pluginID: String,
        titleKey: String,
        iconName: String,
        order: Int,
        presentation: PluginSettingsPresentation
    ) {
        self.pluginID = pluginID
        self.titleKey = titleKey
        self.iconName = iconName
        self.order = order
        self.presentation = presentation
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

public protocol ShortcutContributing: WeavePlugin {
    var shortcutDescriptors: [PluginShortcutDescriptor] { get }
}

public protocol SettingsContributing: WeavePlugin {
    var settingsDescriptor: PluginSettingsDescriptor { get }
}
