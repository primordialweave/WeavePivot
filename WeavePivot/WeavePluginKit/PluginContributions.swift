import Foundation
import UniformTypeIdentifiers

// MARK: - Typed Kernel Event Bus (`PLUGIN_ARCHITECTURE.md §9`)

/// Finite strongly-typed event catalog broadcast by `WeaveKernel` over `AsyncStream`.
/// Free-form string event names are intentionally disallowed to prevent fragile implicit coupling.
public enum KernelEvent: Sendable, Equatable {
    case mistShieldChanged(enabled: Bool)
    case assetCollected(assetID: UUID, kind: AssetKind, scopes: Set<RetentionScope>)
    case assetUpdated(assetID: UUID)
    case assetsRemoved(assetIDs: Set<UUID>)
    case clipboardPausedChanged(paused: Bool)
    case workspaceProfileChanged(profileID: String?)
    case frontmostAppChanged(bundleID: String?)
    case pluginStateChanged(pluginID: String, isActive: Bool)
    case pluginSettingChanged(pluginID: String, key: String, value: PluginSettingValue?)
    case safeModeActivated
}

// MARK: - Executable Flow Step Contract (`FlowStepExecuting`)

/// Self-contained pipeline item exchanged between `WorkflowOrchestrator` and plugin-supplied Flow steps.
/// Supports both inline memory `data` and streaming managed temp `fileURL` payloads (`FLOW-P1-01`)
/// plus structured `metadata` (source bundle ID, original filename, pixel size, etc.).
public struct PluginFlowItem: Codable, Sendable, Equatable {
    public var kind: AssetKind
    public var data: Data
    public var text: String?
    public var stem: String
    public var fileExtension: String
    public var fileURL: URL?
    public var metadata: [String: String]

    public init(
        kind: AssetKind,
        data: Data,
        text: String? = nil,
        stem: String,
        fileExtension: String,
        fileURL: URL? = nil,
        metadata: [String: String] = [:]
    ) {
        self.kind = kind
        self.data = data
        self.text = text
        self.stem = stem
        self.fileExtension = fileExtension
        self.fileURL = fileURL
        self.metadata = metadata
    }

    enum CodingKeys: String, CodingKey {
        case kind, data, text, stem, fileExtension, fileURL, metadata
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.kind = try c.decode(AssetKind.self, forKey: .kind)
        self.data = try c.decodeIfPresent(Data.self, forKey: .data) ?? Data()
        self.text = try c.decodeIfPresent(String.self, forKey: .text)
        self.stem = try c.decodeIfPresent(String.self, forKey: .stem) ?? "item"
        self.fileExtension = try c.decodeIfPresent(String.self, forKey: .fileExtension) ?? "dat"
        self.fileURL = try c.decodeIfPresent(URL.self, forKey: .fileURL)
        self.metadata = try c.decodeIfPresent([String: String].self, forKey: .metadata) ?? [:]
    }

    /// Best-effort byte size without forcing a full file read for spilled temp payloads.
    public var resolvedByteCount: Int {
        if !data.isEmpty { return data.count }
        if let fileURL,
           let size = (try? fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) {
            return max(0, size)
        }
        return text?.utf8.count ?? 0
    }

    /// Transparently reads inline or file-backed payload bytes.
    public func readPayloadData() throws -> Data {
        if !data.isEmpty { return data }
        if let fileURL {
            return try Data(contentsOf: fileURL)
        }
        if let text {
            return Data(text.utf8)
        }
        return Data()
    }
}

/// Executable flow operator trait layered on top of `FlowStepContributing`.
public protocol FlowStepExecuting: FlowStepContributing {
    func executeFlowStep(
        stepID: String,
        inputs: [PluginFlowItem],
        parameters: [String: PluginSettingValue]
    ) async throws -> [PluginFlowItem]
}

// MARK: - Executable Desk Context, Quick Command & Shortcut Contracts

/// Executable Weave Desk context-menu / batch-bar action trait.
public protocol DeskContextExecuting: DeskContextContributing {
    func executeDeskContextAction(actionID: String, assets: [WeaveAsset]) async throws
}

/// Executable Island / global quick-command trait.
public protocol QuickCommandExecuting: QuickCommandContributing {
    func executeQuickCommand(commandID: String) async throws
}

/// Executable global shortcut handler for dynamically registered plugin shortcuts.
public protocol ShortcutExecuting: ShortcutContributing {
    func executeShortcut(actionID: String) async throws
}

/// Settings change notification receiver so plugins react cleanly without host hardcoding.
public protocol PluginSettingsObserving: WeavePlugin {
    func handleSettingChanged(key: String, value: PluginSettingValue?) async
}

/// Optional host-scheduled periodic refresh hook invoked ONLY when the user explicitly opts into auto-refresh
/// and network access (`ADR-026`, `MOT-03`). Returns `true` when plugin state updated and UI surfaces should refresh.
public protocol ScheduledRefreshProviding: WeavePlugin {
    func performScheduledRefresh() async -> Bool
}

// MARK: - Dynamic Hub Declarative Page & Island Panel Drop Handling

/// Allows any plugin with `HubSidebarContributing` to render a full-fidelity native Liquid Jade page
/// in the main window without hardcoding a `ShellHubSidebarTab` case.
public protocol HubDeclarativeViewProviding: HubSidebarContributing {
    func renderHubView(
        searchQuery: String,
        fieldValues: [String: PluginSettingValue]
    ) async -> JadeDeclarativeViewSnapshot
    func handleHubAction(_ event: JadeDeclarativeActionEvent) async -> JadeDeclarativeViewSnapshot?
}

/// Extends `IslandPanelContributing` with actionable quick tiles and UTType-matched top-edge drop handlers.
public protocol IslandDropHandling: IslandPanelContributing {
    var islandPanelActions: [QuickCommandDescriptor] { get }
    /// Handles dropped files/payloads matching `acceptedDropTypeIdentifiers` and returns an optional result summary.
    func handleIslandDrop(urls: [URL], typeIdentifiers: [String]) async throws -> String?
}

public extension IslandDropHandling {
    var islandPanelActions: [QuickCommandDescriptor] { [] }
}

// MARK: - Unified Top-Right Workspace Search (`WorkspaceSearchContributing`)

/// Search hit contributed by a plugin to the top-right workspace search (`⌘K` / `⌘F`).
public struct PluginSearchResult: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let pluginID: String
    public let title: String
    public let subtitle: String?
    public let iconName: String
    public let categoryLabel: String?
    public let score: Double

    public init(
        id: String,
        pluginID: String,
        title: String,
        subtitle: String? = nil,
        iconName: String = "plugins",
        categoryLabel: String? = nil,
        score: Double = 1.0
    ) {
        self.id = id
        self.pluginID = pluginID
        self.title = title
        self.subtitle = subtitle
        self.iconName = iconName
        self.categoryLabel = categoryLabel
        self.score = score
    }
}

/// Enables cross-plugin federated search from the top-right `ShellWorkspaceSearchField` (`⌘K`/`⌘F`).
public protocol WorkspaceSearchContributing: WeavePlugin {
    func searchWorkspace(query: String, mistEnabled: Bool) async -> [PluginSearchResult]
    func openSearchResult(_ result: PluginSearchResult) async
}

// MARK: - Toolbox Micro-Tool Registration (`ToolboxToolContributing`)

/// Lightweight tool registered inside the Toolbox grid without consuming a top-level Hub sidebar slot.
public struct PluginToolboxToolDescriptor: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let pluginID: String
    public let titleKey: String
    public let badgeKey: String?
    public let iconName: String
    public let keywords: String

    public init(
        id: String,
        pluginID: String,
        titleKey: String,
        badgeKey: String? = nil,
        iconName: String = "plugins",
        keywords: String = ""
    ) {
        self.id = id
        self.pluginID = pluginID
        self.titleKey = titleKey
        self.badgeKey = badgeKey
        self.iconName = iconName
        self.keywords = keywords
    }

    enum CodingKeys: String, CodingKey {
        case id, pluginID, titleKey, badgeKey, iconName, keywords
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(String.self, forKey: .id)
        self.pluginID = try container.decode(String.self, forKey: .pluginID)
        self.titleKey = try container.decode(String.self, forKey: .titleKey)
        self.badgeKey = try container.decodeIfPresent(String.self, forKey: .badgeKey)
        self.iconName = try container.decodeIfPresent(String.self, forKey: .iconName) ?? "plugins"
        self.keywords = try container.decodeIfPresent(String.self, forKey: .keywords) ?? ""
    }
}

public protocol ToolboxToolContributing: WeavePlugin {
    var toolboxTools: [PluginToolboxToolDescriptor] { get }
    func renderToolboxTool(
        toolID: String,
        fieldValues: [String: PluginSettingValue]
    ) async -> JadeDeclarativeViewSnapshot
    func handleToolboxAction(_ event: JadeDeclarativeActionEvent) async -> JadeDeclarativeViewSnapshot?
}

// MARK: - Golden Weft & Asset Micro-Transforms (`AssetTransformContributing`)

/// Inline transformation action injected into Golden Weft / Clipboard / Desk asset menus.
public struct PluginAssetTransformDescriptor: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let pluginID: String
    public let titleKey: String
    public let iconName: String
    public let supportedKinds: Set<AssetKind>
    public let supportedTypeIdentifiers: [String]

    public init(
        id: String,
        pluginID: String,
        titleKey: String,
        iconName: String = "plugins",
        supportedKinds: Set<AssetKind> = [.text],
        supportedTypeIdentifiers: [String] = []
    ) {
        self.id = id
        self.pluginID = pluginID
        self.titleKey = titleKey
        self.iconName = iconName
        self.supportedKinds = supportedKinds
        self.supportedTypeIdentifiers = supportedTypeIdentifiers
    }

    enum CodingKeys: String, CodingKey {
        case id, pluginID, titleKey, iconName, supportedKinds, supportedTypeIdentifiers
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(String.self, forKey: .id)
        self.pluginID = try container.decode(String.self, forKey: .pluginID)
        self.titleKey = try container.decode(String.self, forKey: .titleKey)
        self.iconName = try container.decodeIfPresent(String.self, forKey: .iconName) ?? "plugins"
        self.supportedKinds = try container.decodeIfPresent(Set<AssetKind>.self, forKey: .supportedKinds) ?? [.text]
        self.supportedTypeIdentifiers = try container.decodeIfPresent([String].self, forKey: .supportedTypeIdentifiers) ?? []
    }

    public func matches(kind: AssetKind, type: UTType? = nil) -> Bool {
        if !supportedKinds.isEmpty && !supportedKinds.contains(kind) {
            return false
        }
        guard !supportedTypeIdentifiers.isEmpty else { return true }
        let candidate = type ?? kind.primaryUTType
        return supportedTypeIdentifiers.contains { raw in
            guard let supported = UTType(raw) else { return false }
            return candidate.conforms(to: supported)
        }
    }
}

public enum PluginAssetTransformOutput: Sendable, Equatable {
    case text(String)
    case asset(WeaveAsset)
}

public protocol AssetTransformContributing: WeavePlugin {
    var assetTransforms: [PluginAssetTransformDescriptor] { get }
    func applyAssetTransform(transformID: String, asset: WeaveAsset) async throws -> PluginAssetTransformOutput
}

// MARK: - Unified Context Shuttle Suggestions (`ContextSuggestionContributing`, ADR-018 #5)

/// Surface where a context suggestion is being evaluated.
public enum PluginSuggestionSurface: String, Codable, Sendable, Equatable {
    case desk
    case toolbox
    case island
}

/// Snapshot handed to pure context suggestion evaluators (automatically sanitized under Mist Shield).
public struct PluginSuggestionContext: Sendable, Equatable {
    public let surface: PluginSuggestionSurface
    public let assets: [WeaveAsset]
    public let latestClipboardText: String?
    public let mistEnabled: Bool

    public init(
        surface: PluginSuggestionSurface,
        assets: [WeaveAsset] = [],
        latestClipboardText: String? = nil,
        mistEnabled: Bool = false
    ) {
        self.surface = surface
        self.assets = mistEnabled ? [] : assets
        self.latestClipboardText = mistEnabled ? nil : latestClipboardText
        self.mistEnabled = mistEnabled
    }
}

/// Non-intrusive contextual recommendation displayed in Desk, Toolbox, or Island.
public struct PluginContextSuggestion: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let pluginID: String
    public let title: String
    public let actionTitle: String
    public let iconName: String
    public let confidence: Double
    public let assetIDs: [UUID]

    public init(
        id: String,
        pluginID: String,
        title: String,
        actionTitle: String,
        iconName: String = "lightbulbHint",
        confidence: Double = 0.8,
        assetIDs: [UUID] = []
    ) {
        self.id = id
        self.pluginID = pluginID
        self.title = title
        self.actionTitle = actionTitle
        self.iconName = iconName
        self.confidence = min(1.0, max(0.0, confidence))
        self.assetIDs = assetIDs
    }
}

public protocol ContextSuggestionContributing: WeavePlugin {
    func evaluateContextSuggestions(for context: PluginSuggestionContext) -> [PluginContextSuggestion]
    func executeContextSuggestion(_ suggestion: PluginContextSuggestion) async throws
}

// MARK: - Menu Bar Contributions (`MenuBarContributing`)

public struct PluginMenuBarItemDescriptor: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let pluginID: String
    public let titleKey: String
    public let isChecked: Bool
    public let isEnabled: Bool
    public let order: Int

    public init(
        id: String,
        pluginID: String,
        titleKey: String,
        isChecked: Bool = false,
        isEnabled: Bool = true,
        order: Int = 50
    ) {
        self.id = id
        self.pluginID = pluginID
        self.titleKey = titleKey
        self.isChecked = isChecked
        self.isEnabled = isEnabled
        self.order = order
    }
}

public protocol MenuBarContributing: WeavePlugin {
    var menuBarItems: [PluginMenuBarItemDescriptor] { get }
    var supportsMenuBarPin: Bool { get }
    /// Commands that the host can read before activating the plugin.
    var pinnedMenuBarItems: [PluginMenuBarItemDescriptor] { get }
    func executeMenuBarItem(itemID: String) async throws
}

public extension MenuBarContributing {
    var supportsMenuBarPin: Bool { false }
    var pinnedMenuBarItems: [PluginMenuBarItemDescriptor] { menuBarItems }
}

// MARK: - Clipboard Privacy Policy Rules (`ClipboardPolicyContributing`)

/// Read-only privacy filtering contribution merged into Clipboard's local exclusion & sensitive regex rules.
public struct PluginClipboardPolicyContribution: Codable, Sendable, Equatable, Identifiable {
    public let pluginID: String
    public let ruleSetTitleKey: String
    public let excludedBundleIDs: Set<String>
    public let sensitiveRegexPatterns: [String]

    public var id: String { pluginID }

    public init(
        pluginID: String,
        ruleSetTitleKey: String,
        excludedBundleIDs: Set<String> = [],
        sensitiveRegexPatterns: [String] = []
    ) {
        self.pluginID = pluginID
        self.ruleSetTitleKey = ruleSetTitleKey
        self.excludedBundleIDs = excludedBundleIDs
        self.sensitiveRegexPatterns = sensitiveRegexPatterns
    }
}

public protocol ClipboardPolicyContributing: WeavePlugin {
    var clipboardPolicyContribution: PluginClipboardPolicyContribution { get }
}

// MARK: - Redacted Diagnostics (`DiagnosticContributing`)

public protocol DiagnosticContributing: WeavePlugin {
    /// Returns key-value health metrics; all keys and values are passed through `LogRedactor`.
    func diagnosticMetrics() async -> [String: String]
}

// MARK: - Deep Links & AppIntents (`DeepLinkContributing`)

public struct PluginDeepLinkRequest: Codable, Sendable, Equatable {
    public let pluginID: String
    public let action: String
    public let parameters: [String: String]
    public let mistEnabled: Bool

    public init(
        pluginID: String,
        action: String,
        parameters: [String: String] = [:],
        mistEnabled: Bool = false
    ) {
        self.pluginID = pluginID
        self.action = action
        self.parameters = parameters
        self.mistEnabled = mistEnabled
    }
}

public struct PluginDeepLinkResponse: Codable, Sendable, Equatable {
    public let succeeded: Bool
    public let message: String?

    public init(succeeded: Bool, message: String? = nil) {
        self.succeeded = succeeded
        self.message = message
    }
}

public protocol DeepLinkContributing: WeavePlugin {
    var supportedDeepLinkActions: [String] { get }
    /// Actions listed here are allowed to execute even while Mist Shield is active (default: none).
    var mistSafeDeepLinkActions: Set<String> { get }
    func handleDeepLink(_ request: PluginDeepLinkRequest) async throws -> PluginDeepLinkResponse
}

public extension DeepLinkContributing {
    var mistSafeDeepLinkActions: Set<String> { [] }
}

// MARK: - Isolated Plugin Localization (`PluginLocalizing`)

public protocol PluginLocalizing: WeavePlugin {
    /// Resolves a localization key using the plugin's own string table (`zh-Hans` / `en`) before host fallback.
    func localizedString(forKey key: String, languageCode: String) -> String?
}

// MARK: - Dynamic Contribution Filtering & External Bundle Manifest

/// Implemented by runtime bridges (`JSCSandboxedPlugin`, `ExtensionKitHostPlugin`) that conform to
/// multiple contribution protocols in Swift while only exposing the subset declared in their bundle.
public protocol DynamicContributionDeclaring: WeavePlugin {
    var declaredContributionPoints: Set<PluginContributionPoint> { get }
}

/// Optional static `contributions.json` bundled inside a `.weaveplugin` directory so the microkernel
/// can render UI entries and enforce permissions before activating JS/XPC runtimes (`PLUGIN_ARCHITECTURE.md §7`).
public struct ExternalPluginContributionsManifest: Codable, Sendable, Equatable {
    public var sidebarItem: HubSidebarDescriptor?
    public var quickCommands: [QuickCommandDescriptor]
    public var deskContextActions: [DeskContextActionDescriptor]
    public var flowSteps: [FlowStepDescriptor]
    public var shortcuts: [PluginShortcutDescriptor]
    public var settings: PluginSettingsDescriptor?
    public var toolboxTools: [PluginToolboxToolDescriptor]
    public var assetTransforms: [PluginAssetTransformDescriptor]
    public var menuBarItems: [PluginMenuBarItemDescriptor]
    public var supportsMenuBarPin: Bool
    public var controlCenterControls: [ControlCenterControlDescriptor]
    public var deepLinkActions: [String]
    public var mistSafeDeepLinkActions: Set<String>
    public var clipboardPolicy: PluginClipboardPolicyContribution?
    public var acceptedDropTypeIdentifiers: [String]
    public var islandPanelActions: [QuickCommandDescriptor]
    public var islandWidgets: [IslandWidgetDescriptor]
    public var supportsWorkspaceSearch: Bool
    public var supportsContextSuggestions: Bool
    public var supportsDiagnostics: Bool
    public var islandWingSlotID: String?

    public init(
        sidebarItem: HubSidebarDescriptor? = nil,
        quickCommands: [QuickCommandDescriptor] = [],
        deskContextActions: [DeskContextActionDescriptor] = [],
        flowSteps: [FlowStepDescriptor] = [],
        shortcuts: [PluginShortcutDescriptor] = [],
        settings: PluginSettingsDescriptor? = nil,
        toolboxTools: [PluginToolboxToolDescriptor] = [],
        assetTransforms: [PluginAssetTransformDescriptor] = [],
        menuBarItems: [PluginMenuBarItemDescriptor] = [],
        supportsMenuBarPin: Bool = false,
        controlCenterControls: [ControlCenterControlDescriptor] = [],
        deepLinkActions: [String] = [],
        mistSafeDeepLinkActions: Set<String> = [],
        clipboardPolicy: PluginClipboardPolicyContribution? = nil,
        acceptedDropTypeIdentifiers: [String] = [],
        islandPanelActions: [QuickCommandDescriptor] = [],
        islandWidgets: [IslandWidgetDescriptor] = [],
        supportsWorkspaceSearch: Bool = false,
        supportsContextSuggestions: Bool = false,
        supportsDiagnostics: Bool = false,
        islandWingSlotID: String? = nil
    ) {
        self.sidebarItem = sidebarItem
        self.quickCommands = quickCommands
        self.deskContextActions = deskContextActions
        self.flowSteps = flowSteps
        self.shortcuts = shortcuts
        self.settings = settings
        self.toolboxTools = toolboxTools
        self.assetTransforms = assetTransforms
        self.menuBarItems = menuBarItems
        self.supportsMenuBarPin = supportsMenuBarPin
        self.controlCenterControls = controlCenterControls
        self.deepLinkActions = deepLinkActions
        self.mistSafeDeepLinkActions = mistSafeDeepLinkActions
        self.clipboardPolicy = clipboardPolicy
        self.acceptedDropTypeIdentifiers = acceptedDropTypeIdentifiers
        self.islandPanelActions = islandPanelActions
        self.islandWidgets = islandWidgets
        self.supportsWorkspaceSearch = supportsWorkspaceSearch
        self.supportsContextSuggestions = supportsContextSuggestions
        self.supportsDiagnostics = supportsDiagnostics
        self.islandWingSlotID = islandWingSlotID
    }

    enum CodingKeys: String, CodingKey {
        case sidebarItem, quickCommands, deskContextActions, flowSteps, shortcuts, settings
        case toolboxTools, assetTransforms, menuBarItems, supportsMenuBarPin, controlCenterControls, deepLinkActions, mistSafeDeepLinkActions
        case clipboardPolicy, acceptedDropTypeIdentifiers, islandPanelActions, islandWidgets
        case supportsWorkspaceSearch, supportsContextSuggestions, supportsDiagnostics, islandWingSlotID
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.sidebarItem = try c.decodeIfPresent(HubSidebarDescriptor.self, forKey: .sidebarItem)
        self.quickCommands = try c.decodeIfPresent([QuickCommandDescriptor].self, forKey: .quickCommands) ?? []
        self.deskContextActions = try c.decodeIfPresent([DeskContextActionDescriptor].self, forKey: .deskContextActions) ?? []
        self.flowSteps = try c.decodeIfPresent([FlowStepDescriptor].self, forKey: .flowSteps) ?? []
        self.shortcuts = try c.decodeIfPresent([PluginShortcutDescriptor].self, forKey: .shortcuts) ?? []
        self.settings = try c.decodeIfPresent(PluginSettingsDescriptor.self, forKey: .settings)
        self.toolboxTools = try c.decodeIfPresent([PluginToolboxToolDescriptor].self, forKey: .toolboxTools) ?? []
        self.assetTransforms = try c.decodeIfPresent([PluginAssetTransformDescriptor].self, forKey: .assetTransforms) ?? []
        self.menuBarItems = try c.decodeIfPresent([PluginMenuBarItemDescriptor].self, forKey: .menuBarItems) ?? []
        self.supportsMenuBarPin = try c.decodeIfPresent(Bool.self, forKey: .supportsMenuBarPin) ?? false
        self.controlCenterControls = try c.decodeIfPresent([ControlCenterControlDescriptor].self, forKey: .controlCenterControls) ?? []
        self.deepLinkActions = try c.decodeIfPresent([String].self, forKey: .deepLinkActions) ?? []
        self.mistSafeDeepLinkActions = try c.decodeIfPresent(Set<String>.self, forKey: .mistSafeDeepLinkActions) ?? []
        self.clipboardPolicy = try c.decodeIfPresent(PluginClipboardPolicyContribution.self, forKey: .clipboardPolicy)
        self.acceptedDropTypeIdentifiers = try c.decodeIfPresent([String].self, forKey: .acceptedDropTypeIdentifiers) ?? []
        self.islandPanelActions = try c.decodeIfPresent([QuickCommandDescriptor].self, forKey: .islandPanelActions) ?? []
        self.islandWidgets = try c.decodeIfPresent([IslandWidgetDescriptor].self, forKey: .islandWidgets) ?? []
        self.supportsWorkspaceSearch = try c.decodeIfPresent(Bool.self, forKey: .supportsWorkspaceSearch) ?? false
        self.supportsContextSuggestions = try c.decodeIfPresent(Bool.self, forKey: .supportsContextSuggestions) ?? false
        self.supportsDiagnostics = try c.decodeIfPresent(Bool.self, forKey: .supportsDiagnostics) ?? false
        self.islandWingSlotID = try c.decodeIfPresent(String.self, forKey: .islandWingSlotID)
    }

    public var declaredPoints: Set<PluginContributionPoint> {
        var points: Set<PluginContributionPoint> = []
        if islandWingSlotID != nil { points.insert(.islandWing) }
        if !acceptedDropTypeIdentifiers.isEmpty || !islandPanelActions.isEmpty || !islandWidgets.isEmpty { points.insert(.islandPanel) }
        if sidebarItem != nil { points.insert(.hubSidebar) }
        if !deskContextActions.isEmpty { points.insert(.deskContext) }
        if !flowSteps.isEmpty { points.insert(.flowStep) }
        if !quickCommands.isEmpty { points.insert(.quickCommand) }
        if !shortcuts.isEmpty { points.insert(.shortcuts) }
        if settings != nil { points.insert(.settings) }
        if supportsWorkspaceSearch { points.insert(.workspaceSearch) }
        if !toolboxTools.isEmpty { points.insert(.toolboxTool) }
        if !assetTransforms.isEmpty { points.insert(.assetTransform) }
        if supportsContextSuggestions { points.insert(.contextSuggestion) }
        if !menuBarItems.isEmpty { points.insert(.menuBar) }
        if !controlCenterControls.isEmpty { points.insert(.controlCenter) }
        if clipboardPolicy != nil { points.insert(.clipboardPolicy) }
        if supportsDiagnostics { points.insert(.diagnostic) }
        if !deepLinkActions.isEmpty { points.insert(.deepLink) }
        return points
    }
}

// MARK: - Capability Upgrade Diff & Failure Quarantine Models (`ADR-016 §10`, `ADR-022`)

/// Computes capability & outbound network domain escalations when installing or upgrading a `.weaveplugin` bundle (`ADR-022`, `ADR-026`).
public struct PluginCapabilityDiff: Codable, Sendable, Equatable {
    public let pluginID: String
    public let previousVersion: String?
    public let incomingVersion: String
    public let addedRequired: Set<PluginCapability>
    public let addedOptional: Set<PluginCapability>
    public let removedCapabilities: Set<PluginCapability>
    public let addedOSPermissions: [OSPermissionKind]
    public let addedNetworkDomains: Set<String>
    public let removedNetworkDomains: Set<String>
    public let addedLocalhostAccess: Bool
    public let addedCustomEndpointsAccess: Bool
    public let trustLevelChanged: Bool

    /// True whenever a fresh install requests privileged capabilities/domains or an upgrade escalates privileges or adds outbound domains/access.
    public var requiresUserApproval: Bool {
        if previousVersion == nil {
            return !addedRequired.isEmpty
                || !addedOptional.isEmpty
                || !addedOSPermissions.isEmpty
                || !addedNetworkDomains.isEmpty
                || addedLocalhostAccess
                || addedCustomEndpointsAccess
        }
        return !addedRequired.isEmpty
            || !addedOptional.isEmpty
            || !addedNetworkDomains.isEmpty
            || addedLocalhostAccess
            || addedCustomEndpointsAccess
            || trustLevelChanged
    }

    public init(
        pluginID: String,
        previousVersion: String?,
        incomingVersion: String,
        addedRequired: Set<PluginCapability>,
        addedOptional: Set<PluginCapability>,
        removedCapabilities: Set<PluginCapability>,
        addedOSPermissions: [OSPermissionKind],
        addedNetworkDomains: Set<String> = [],
        removedNetworkDomains: Set<String> = [],
        addedLocalhostAccess: Bool = false,
        addedCustomEndpointsAccess: Bool = false,
        trustLevelChanged: Bool
    ) {
        self.pluginID = pluginID
        self.previousVersion = previousVersion
        self.incomingVersion = incomingVersion
        self.addedRequired = addedRequired
        self.addedOptional = addedOptional
        self.removedCapabilities = removedCapabilities
        self.addedOSPermissions = addedOSPermissions
        self.addedNetworkDomains = addedNetworkDomains
        self.removedNetworkDomains = removedNetworkDomains
        self.addedLocalhostAccess = addedLocalhostAccess
        self.addedCustomEndpointsAccess = addedCustomEndpointsAccess
        self.trustLevelChanged = trustLevelChanged
    }

    enum CodingKeys: String, CodingKey {
        case pluginID
        case previousVersion
        case incomingVersion
        case addedRequired
        case addedOptional
        case removedCapabilities
        case addedOSPermissions
        case addedNetworkDomains
        case removedNetworkDomains
        case addedLocalhostAccess
        case addedCustomEndpointsAccess
        case trustLevelChanged
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.pluginID = try container.decode(String.self, forKey: .pluginID)
        self.previousVersion = try container.decodeIfPresent(String.self, forKey: .previousVersion)
        self.incomingVersion = try container.decode(String.self, forKey: .incomingVersion)
        self.addedRequired = try container.decodeIfPresent(Set<PluginCapability>.self, forKey: .addedRequired) ?? []
        self.addedOptional = try container.decodeIfPresent(Set<PluginCapability>.self, forKey: .addedOptional) ?? []
        self.removedCapabilities = try container.decodeIfPresent(Set<PluginCapability>.self, forKey: .removedCapabilities) ?? []
        self.addedOSPermissions = try container.decodeIfPresent([OSPermissionKind].self, forKey: .addedOSPermissions) ?? []
        self.addedNetworkDomains = try container.decodeIfPresent(Set<String>.self, forKey: .addedNetworkDomains) ?? []
        self.removedNetworkDomains = try container.decodeIfPresent(Set<String>.self, forKey: .removedNetworkDomains) ?? []
        self.addedLocalhostAccess = try container.decodeIfPresent(Bool.self, forKey: .addedLocalhostAccess) ?? false
        self.addedCustomEndpointsAccess = try container.decodeIfPresent(Bool.self, forKey: .addedCustomEndpointsAccess) ?? false
        self.trustLevelChanged = try container.decodeIfPresent(Bool.self, forKey: .trustLevelChanged) ?? false
    }

    public static func compute(previous: PluginManifest?, incoming: PluginManifest) -> PluginCapabilityDiff {
        let prevAll = previous?.allDeclaredCapabilities ?? []
        let incomingAll = incoming.allDeclaredCapabilities
        let addedRequired = incoming.requiredCapabilities.subtracting(prevAll)
        let addedOptional = incoming.optionalCapabilities.subtracting(prevAll)
        let removed = prevAll.subtracting(incomingAll)
        let prevOS = Set(prevAll.compactMap(\.requiredOSPermission))
        let addedOS = OSPermissionKind.allCases.filter { perm in
            !prevOS.contains(perm) && incomingAll.contains { $0.requiredOSPermission == perm }
        }
        let prevDomains = previous?.networkPolicy?.normalizedDeclaredHosts ?? []
        let incomingDomains = incoming.networkPolicy?.normalizedDeclaredHosts ?? []
        let addedDomains = incomingDomains.subtracting(prevDomains)
        let removedDomains = prevDomains.subtracting(incomingDomains)
        let addedLocalhost = (previous?.networkPolicy?.allowLocalhost != true)
            && (incoming.networkPolicy?.allowLocalhost == true)
        let addedCustomEndpoints = (previous?.networkPolicy?.allowUserCustomEndpoints != true)
            && (incoming.networkPolicy?.allowUserCustomEndpoints == true)
        let trustChanged = previous != nil && previous?.trustLevel != incoming.trustLevel
        return PluginCapabilityDiff(
            pluginID: incoming.id,
            previousVersion: previous?.version,
            incomingVersion: incoming.version,
            addedRequired: addedRequired,
            addedOptional: addedOptional,
            removedCapabilities: removed,
            addedOSPermissions: addedOS,
            addedNetworkDomains: addedDomains,
            removedNetworkDomains: removedDomains,
            addedLocalhostAccess: addedLocalhost,
            addedCustomEndpointsAccess: addedCustomEndpoints,
            trustLevelChanged: trustChanged
        )
    }
}

/// Persisted startup failure counter powering 3-strike quarantine (`ADR-016 §10`).
public struct PluginFailureRecord: Codable, Sendable, Equatable {
    public var consecutiveFailures: Int
    public var lastErrorReason: String
    public var lastFailedAt: Date
    public var isQuarantined: Bool

    public init(
        consecutiveFailures: Int = 0,
        lastErrorReason: String = "",
        lastFailedAt: Date = Date(),
        isQuarantined: Bool = false
    ) {
        self.consecutiveFailures = max(0, consecutiveFailures)
        self.lastErrorReason = lastErrorReason
        self.lastFailedAt = lastFailedAt
        self.isQuarantined = isQuarantined
    }
}
