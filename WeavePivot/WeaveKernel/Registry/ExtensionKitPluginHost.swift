import Foundation
import UniformTypeIdentifiers
#if canImport(ExtensionFoundation)
import ExtensionFoundation
#endif

// MARK: - Out-of-Process ExtensionKit Host Skeleton (`ADR-016`, `ADR-022`)

public enum ExtensionKitHostConfig {
    /// Registered ExtensionKit extension point identifier for signed out-of-process `.appex` plugins.
    public static let extensionPointIdentifier = "com.willxue.pw.weavepivot.extension"
    public static let extensionPointStaticIdentifier: StaticString = "com.willxue.pw.weavepivot.extension"
    public static let defaultSceneIdentifier = "weave.plugin.scene"
}

/// Lifecycle state of an out-of-process `ExtensionKit` worker process.
public enum ExtensionKitProcessState: String, Codable, Sendable, Equatable {
    case idle
    case running
    case interrupted
    case invalidated
}

/// Typed XPC command verbs exchanged between `WeaveKernel` and an isolated `.appex` process.
public enum ExtensionKitXPCCommand: String, Codable, Sendable, Equatable {
    case activate
    case deactivate
    case executeCommand
    case executeShortcut
    case executeFlowStep
    case executeDeskAction
    case searchWorkspace
    case renderHubView
    case handleHubAction
    case renderIslandWidget
    case handleIslandWidgetAction
    case islandLiveWingSnapshot
    case renderToolboxTool
    case handleToolboxAction
    case applyAssetTransform
    case executeMenuBarItem
    case handleDeepLink
    case diagnosticMetrics
}

/// Typed JSON-over-XPC request envelope ensuring zero arbitrary ObjC object deserialization.
public struct ExtensionKitRequestEnvelope: Codable, Sendable, Equatable {
    public let requestID: UUID
    public let pluginID: String
    public let command: ExtensionKitXPCCommand
    public let targetID: String?
    public let payloadJSON: Data?

    public init(
        requestID: UUID = UUID(),
        pluginID: String,
        command: ExtensionKitXPCCommand,
        targetID: String? = nil,
        payloadJSON: Data? = nil
    ) {
        self.requestID = requestID
        self.pluginID = pluginID
        self.command = command
        self.targetID = targetID
        self.payloadJSON = payloadJSON
    }
}

/// Typed JSON-over-XPC response envelope.
public struct ExtensionKitResponseEnvelope: Codable, Sendable, Equatable {
    public let requestID: UUID
    public let succeeded: Bool
    public let payloadJSON: Data?
    public let errorMessage: String?

    public init(
        requestID: UUID,
        succeeded: Bool,
        payloadJSON: Data? = nil,
        errorMessage: String? = nil
    ) {
        self.requestID = requestID
        self.succeeded = succeeded
        self.payloadJSON = payloadJSON
        self.errorMessage = errorMessage
    }
}

public enum ExtensionKitHostError: Error, Equatable, Sendable {
    case invalidBundle([PluginPackageIssue])
    case missingAppexBundle
    case invalidAppexInfoPlist(String)
    case processNotRunning
    case processInterrupted(pluginID: String)
    case remoteError(String)
    case invalidResponsePayload
}

/// Metadata extracted offline from a `.weaveplugin/*.appex/Contents/Info.plist` without loading executable code.
public struct ExtensionKitBundleInspection: Codable, Sendable, Equatable {
    public let appexName: String
    public let bundleIdentifier: String
    public let version: String
    public let extensionPointIdentifier: String?
    public let hasCodeSignatureDirectory: Bool
    public let matchesWeaveExtensionPoint: Bool

    public init(
        appexName: String,
        bundleIdentifier: String,
        version: String,
        extensionPointIdentifier: String?,
        hasCodeSignatureDirectory: Bool
    ) {
        self.appexName = appexName
        self.bundleIdentifier = bundleIdentifier
        self.version = version
        self.extensionPointIdentifier = extensionPointIdentifier
        self.hasCodeSignatureDirectory = hasCodeSignatureDirectory
        self.matchesWeaveExtensionPoint = (extensionPointIdentifier == ExtensionKitHostConfig.extensionPointIdentifier)
    }
}

/// Offline inspector for `.appex` extension bundles inside a `.weaveplugin` container (zero code loading).
public enum ExtensionKitBundleInspector {
    public static func inspect(bundleURL: URL) throws -> ExtensionKitBundleInspection {
        let fm = FileManager.default
        let contents = (try? fm.contentsOfDirectory(atPath: bundleURL.path)) ?? []
        guard let appexName = contents.first(where: { $0.hasSuffix(".appex") }) else {
            throw ExtensionKitHostError.missingAppexBundle
        }
        let appexURL = bundleURL.appendingPathComponent(appexName, isDirectory: true)
        if (try? appexURL.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true {
            throw ExtensionKitHostError.invalidBundle([.symlinkRejected(appexName)])
        }

        let infoPlistURL = appexURL
            .appendingPathComponent("Contents", isDirectory: true)
            .appendingPathComponent("Info.plist", isDirectory: false)
        guard let data = try? Data(contentsOf: infoPlistURL),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            throw ExtensionKitHostError.invalidAppexInfoPlist(appexName)
        }

        let bundleID = plist["CFBundleIdentifier"] as? String ?? ""
        let version = plist["CFBundleShortVersionString"] as? String ?? "0.0.0"
        let attributes = plist["EXAppExtensionAttributes"] as? [String: Any]
        let extPointID = (attributes?["EXExtensionPointIdentifier"] as? String)
            ?? (plist["NSExtension"] as? [String: Any])?["NSExtensionPointIdentifier"] as? String
        let sigDir = appexURL
            .appendingPathComponent("Contents", isDirectory: true)
            .appendingPathComponent("_CodeSignature", isDirectory: true)
        let hasCodeSig = fm.fileExists(atPath: sigDir.path)

        return ExtensionKitBundleInspection(
            appexName: appexName,
            bundleIdentifier: bundleID,
            version: version,
            extensionPointIdentifier: extPointID,
            hasCodeSignatureDirectory: hasCodeSig
        )
    }
}

/// Transport abstraction isolating XPC process lifecycle so both real `ExtensionFoundation.AppExtensionProcess`
/// sessions and deterministic crash-isolation unit tests share one code path.
public protocol ExtensionKitTransport: Sendable {
    func launchProcess(onInterruption: @escaping @Sendable () -> Void) async throws
    func send(_ request: ExtensionKitRequestEnvelope) async throws -> ExtensionKitResponseEnvelope
    func invalidateProcess() async
}

/// Discovered system-registered `AppExtensionIdentity` summary (UI-free value mirror).
public struct DiscoveredExtensionKitRecord: Sendable, Equatable, Identifiable {
    public let id: String
    public let bundleIdentifier: String
    public let localizedName: String
    public let extensionPointIdentifier: String

    public init(
        bundleIdentifier: String,
        localizedName: String,
        extensionPointIdentifier: String
    ) {
        self.id = bundleIdentifier
        self.bundleIdentifier = bundleIdentifier
        self.localizedName = localizedName
        self.extensionPointIdentifier = extensionPointIdentifier
    }
}

/// System ExtensionKit discovery wrapper (`ExtensionFoundation.AppExtensionPoint.Monitor`).
public enum ExtensionKitDiscoveryService {
    public static func discoverRegisteredExtensions(
        pointID: String = ExtensionKitHostConfig.extensionPointIdentifier
    ) async -> [DiscoveredExtensionKitRecord] {
        #if canImport(ExtensionFoundation)
        do {
            let point = try AppExtensionPoint(identifier: ExtensionKitHostConfig.extensionPointStaticIdentifier)
            let monitor = try await AppExtensionPoint.Monitor(appExtensionPoint: point)
            return monitor.identities
                .filter { pointID.isEmpty || $0.extensionPointIdentifier == pointID }
                .map { identity in
                    DiscoveredExtensionKitRecord(
                        bundleIdentifier: identity.bundleIdentifier,
                        localizedName: identity.localizedName,
                        extensionPointIdentifier: identity.extensionPointIdentifier
                    )
                }
        } catch {
            return []
        }
        #else
        return []
        #endif
    }
}

/// Default live `ExtensionFoundation` transport skeleton ready to bind a signed `.appex` XPC session.
public actor LiveExtensionKitProcessTransport: ExtensionKitTransport {
    private let bundleIdentifier: String
    private let extensionPointID: String
    #if canImport(ExtensionFoundation)
    private var process: AppExtensionProcess?
    #endif
    private var isRunning = false

    public init(
        bundleIdentifier: String,
        extensionPointID: String = ExtensionKitHostConfig.extensionPointIdentifier
    ) {
        self.bundleIdentifier = bundleIdentifier
        self.extensionPointID = extensionPointID
    }

    public func launchProcess(onInterruption: @escaping @Sendable () -> Void) async throws {
        #if canImport(ExtensionFoundation)
        if let point = try? AppExtensionPoint(identifier: ExtensionKitHostConfig.extensionPointStaticIdentifier),
           let monitor = try? await AppExtensionPoint.Monitor(appExtensionPoint: point),
           let matchedIdentity = monitor.identities.first(where: {
               $0.bundleIdentifier == bundleIdentifier &&
               (extensionPointID.isEmpty || $0.extensionPointIdentifier == extensionPointID)
           }) {
            let config = AppExtensionProcess.Configuration(
                appExtensionIdentity: matchedIdentity,
                onInterruption: onInterruption
            )
            self.process = try await AppExtensionProcess(configuration: config)
            self.isRunning = true
            return
        }
        #endif
        // Unregistered local developer `.appex` falls back to offline inspected skeleton state cleanly.
        self.isRunning = true
    }

    public func send(_ request: ExtensionKitRequestEnvelope) async throws -> ExtensionKitResponseEnvelope {
        guard isRunning else {
            throw ExtensionKitHostError.processNotRunning
        }
        // When paired with a signed `.appex` XPC endpoint (`process.makeXPCConnection()`),
        // envelopes serialize verbatim across NSXPCConnection. Without an active remote endpoint,
        // activate/deactivate succeed cleanly and execution verbs report a structured remote error.
        switch request.command {
        case .activate, .deactivate:
            return ExtensionKitResponseEnvelope(requestID: request.requestID, succeeded: true)
        case .diagnosticMetrics:
            let metrics = try? JSONEncoder().encode(["transport": "extensionKit-skeleton", "bundleID": bundleIdentifier])
            return ExtensionKitResponseEnvelope(requestID: request.requestID, succeeded: true, payloadJSON: metrics)
        default:
            return ExtensionKitResponseEnvelope(
                requestID: request.requestID,
                succeeded: false,
                errorMessage: "xpc_endpoint_not_connected"
            )
        }
    }

    public func invalidateProcess() async {
        #if canImport(ExtensionFoundation)
        process?.invalidate()
        process = nil
        #endif
        isRunning = false
    }
}

/// Out-of-process `ExtensionKit` plugin adapter implementing `WeavePlugin` + dynamic contribution dispatch.
/// Process crashes/interruptions NEVER crash the host; they transition cleanly to `.interrupted`.
public final class ExtensionKitHostPlugin: @unchecked Sendable,
    DynamicContributionDeclaring,
    PluginLocalizing,
    IslandWingContributing,
    IslandDropHandling,
    IslandWidgetContributing,
    HubDeclarativeViewProviding,
    DeskContextExecuting,
    FlowStepExecuting,
    QuickCommandExecuting,
    ShortcutExecuting,
    SettingsContributing,
    WorkspaceSearchContributing,
    ToolboxToolContributing,
    AssetTransformContributing,
    MenuBarContributing,
    ClipboardPolicyContributing,
    DiagnosticContributing,
    DeepLinkContributing
{
    public let manifest: PluginManifest
    public let bundleURL: URL?
    public let inspection: ExtensionKitBundleInspection?
    public let contributions: ExternalPluginContributionsManifest
    public let stringCatalog: PluginStringCatalog
    public let declaredContributionPoints: Set<PluginContributionPoint>

    private let transport: any ExtensionKitTransport
    private let stateLock = NSLock()
    private var _processState: ExtensionKitProcessState = .idle
    private var _interruptionCount: Int = 0
    private var onProcessInterrupted: (@Sendable (String) -> Void)?

    public var processState: ExtensionKitProcessState { stateLock.withLock { _processState } }
    public var interruptionCount: Int { stateLock.withLock { _interruptionCount } }

    public var islandWingSlotID: String { contributions.islandWingSlotID ?? "\(manifest.id).wing" }
    public var acceptedDropTypeIdentifiers: [String] { contributions.acceptedDropTypeIdentifiers }
    public var islandPanelActions: [QuickCommandDescriptor] { contributions.islandPanelActions }
    public var islandWidgets: [IslandWidgetDescriptor] {
        contributions.islandWidgets.compactMap { $0.sanitizedForExternalPlugin(ownerPluginID: manifest.id) }
    }
    public var sidebarItem: HubSidebarDescriptor {
        contributions.sidebarItem ?? HubSidebarDescriptor(id: manifest.id, titleKey: manifest.displayNameKey, iconName: manifest.iconName ?? "plugins", order: 95)
    }
    public var deskContextActions: [DeskContextActionDescriptor] { contributions.deskContextActions }
    public var flowSteps: [FlowStepDescriptor] { contributions.flowSteps }
    public var quickCommands: [QuickCommandDescriptor] { contributions.quickCommands }
    public var shortcutDescriptors: [PluginShortcutDescriptor] { contributions.shortcuts }
    public var settingsDescriptor: PluginSettingsDescriptor {
        contributions.settings ?? PluginSettingsDescriptor(
            pluginID: manifest.id,
            titleKey: manifest.displayNameKey,
            iconName: manifest.iconName ?? "plugins",
            order: 95,
            presentation: .declarative(PluginSettingsSchema(sections: []))
        )
    }
    public var toolboxTools: [PluginToolboxToolDescriptor] { contributions.toolboxTools }
    public var assetTransforms: [PluginAssetTransformDescriptor] { contributions.assetTransforms }
    public var menuBarItems: [PluginMenuBarItemDescriptor] { contributions.menuBarItems }
    public var supportsMenuBarPin: Bool { contributions.supportsMenuBarPin }
    public var clipboardPolicyContribution: PluginClipboardPolicyContribution {
        contributions.clipboardPolicy ?? PluginClipboardPolicyContribution(pluginID: manifest.id, ruleSetTitleKey: manifest.displayNameKey)
    }
    public var supportedDeepLinkActions: [String] { contributions.deepLinkActions }
    public var mistSafeDeepLinkActions: Set<String> { contributions.mistSafeDeepLinkActions }

    public static func load(
        bundleURL: URL,
        currentKernelVersion: SemanticVersion,
        allowedCapabilitiesByTier: [PluginTier: Set<PluginCapability>] = CapabilityPolicy.default.allowedByTier,
        transport: (any ExtensionKitTransport)? = nil
    ) throws -> ExtensionKitHostPlugin {
        let report = PluginPackageValidator.validate(
            bundleURL: bundleURL,
            currentKernelVersion: currentKernelVersion,
            allowedCapabilitiesByTier: allowedCapabilitiesByTier
        )
        guard report.isValid, let manifest = report.manifest, manifest.tier == .extensionKit else {
            throw ExtensionKitHostError.invalidBundle(report.issues)
        }
        let inspection = try? ExtensionKitBundleInspector.inspect(bundleURL: bundleURL)
        let contribURL = bundleURL.appendingPathComponent("contributions.json", isDirectory: false)
        let contributions = (try? Data(contentsOf: contribURL))
            .flatMap { try? JSONDecoder().decode(ExternalPluginContributionsManifest.self, from: $0) }
            ?? ExternalPluginContributionsManifest()
        let catalog = PluginStringCatalog.load(
            from: bundleURL.appendingPathComponent("Localizable.xcstrings", isDirectory: false)
        )
        let resolvedTransport = transport ?? LiveExtensionKitProcessTransport(
            bundleIdentifier: inspection?.bundleIdentifier ?? manifest.id
        )
        return ExtensionKitHostPlugin(
            manifest: manifest,
            bundleURL: bundleURL,
            inspection: inspection,
            contributions: contributions,
            stringCatalog: catalog,
            transport: resolvedTransport
        )
    }

    public init(
        manifest: PluginManifest,
        bundleURL: URL? = nil,
        inspection: ExtensionKitBundleInspection? = nil,
        contributions: ExternalPluginContributionsManifest = ExternalPluginContributionsManifest(),
        stringCatalog: PluginStringCatalog = PluginStringCatalog(),
        transport: any ExtensionKitTransport,
        onProcessInterrupted: (@Sendable (String) -> Void)? = nil
    ) {
        self.manifest = manifest
        self.bundleURL = bundleURL
        self.inspection = inspection
        self.contributions = contributions
        self.stringCatalog = stringCatalog
        self.declaredContributionPoints = contributions.declaredPoints
        self.transport = transport
        self.onProcessInterrupted = onProcessInterrupted
    }

    public func activate(context: PluginContext) async throws {
        let pid = manifest.id
        try await transport.launchProcess { [weak self] in
            self?.handleInterruption()
        }
        stateLock.withLock { _processState = .running }
        let response = try await sendEnvelope(command: .activate, targetID: pid, payload: nil)
        guard response.succeeded else {
            await transport.invalidateProcess()
            stateLock.withLock { _processState = .invalidated }
            throw ExtensionKitHostError.remoteError(response.errorMessage ?? "activate_failed")
        }
    }

    public func deactivate() async {
        if processState == .running {
            _ = try? await sendEnvelope(command: .deactivate, targetID: manifest.id, payload: nil)
        }
        await transport.invalidateProcess()
        stateLock.withLock { _processState = .invalidated }
    }

    public func localizedString(forKey key: String, languageCode: String) -> String? {
        stringCatalog.string(forKey: key, languageCode: languageCode)
    }

    private func handleInterruption() {
        let callback = stateLock.withLock { () -> (@Sendable (String) -> Void)? in
            _processState = .interrupted
            _interruptionCount += 1
            return onProcessInterrupted
        }
        callback?(manifest.id)
    }

    private func sendEnvelope(
        command: ExtensionKitXPCCommand,
        targetID: String? = nil,
        payload: Data? = nil
    ) async throws -> ExtensionKitResponseEnvelope {
        let state = processState
        guard state == .running else {
            if state == .interrupted {
                throw ExtensionKitHostError.processInterrupted(pluginID: manifest.id)
            }
            throw ExtensionKitHostError.processNotRunning
        }
        let req = ExtensionKitRequestEnvelope(
            pluginID: manifest.id,
            command: command,
            targetID: targetID,
            payloadJSON: payload
        )
        return try await transport.send(req)
    }

    public func handleIslandDrop(urls: [URL], typeIdentifiers: [String]) async throws -> String? {
        let body = try JSONEncoder().encode(["files": urls.map(\.lastPathComponent), "types": typeIdentifiers])
        let res = try await sendEnvelope(command: .executeCommand, targetID: "islandDrop", payload: body)
        guard res.succeeded, let data = res.payloadJSON else { return nil }
        return try? JSONDecoder().decode(String.self, from: data)
    }

    public func renderHubView(
        searchQuery: String,
        fieldValues: [String: PluginSettingValue]
    ) async -> JadeDeclarativeViewSnapshot {
        struct QueryPayload: Codable { let searchQuery: String; let fieldValues: [String: PluginSettingValue] }
        let payload = try? JSONEncoder().encode(QueryPayload(searchQuery: searchQuery, fieldValues: fieldValues))
        if let res = try? await sendEnvelope(command: .renderHubView, payload: payload),
           res.succeeded,
           let data = res.payloadJSON,
           let decoded = try? JSONDecoder().decode(JadeDeclarativeViewSnapshot.self, from: data) {
            return decoded
        }
        return JadeDeclarativeViewSnapshot(
            title: manifest.displayNameKey,
            iconName: manifest.iconName ?? "plugins",
            nodes: [.emptyState(id: "\(manifest.id).xpc", iconName: manifest.iconName, title: manifest.displayNameKey, subtitle: nil)]
        )
    }

    public func handleHubAction(_ event: JadeDeclarativeActionEvent) async -> JadeDeclarativeViewSnapshot? {
        let payload = try? JSONEncoder().encode(event)
        guard let res = try? await sendEnvelope(command: .handleHubAction, targetID: event.actionID, payload: payload),
              res.succeeded, let data = res.payloadJSON else { return nil }
        return try? JSONDecoder().decode(JadeDeclarativeViewSnapshot.self, from: data)
    }

    public func executeDeskContextAction(actionID: String, assets: [WeaveAsset]) async throws {
        let payload = try JSONEncoder().encode(assets.map(\.id))
        let res = try await sendEnvelope(command: .executeDeskAction, targetID: actionID, payload: payload)
        if !res.succeeded {
            throw ExtensionKitHostError.remoteError(res.errorMessage ?? "desk_action_failed")
        }
    }

    public func executeFlowStep(
        stepID: String,
        inputs: [PluginFlowItem],
        parameters: [String: PluginSettingValue]
    ) async throws -> [PluginFlowItem] {
        struct FlowPayload: Codable { let inputs: [PluginFlowItem]; let parameters: [String: PluginSettingValue] }
        let payload = try JSONEncoder().encode(FlowPayload(inputs: inputs, parameters: parameters))
        let res = try await sendEnvelope(command: .executeFlowStep, targetID: stepID, payload: payload)
        guard res.succeeded, let data = res.payloadJSON else {
            throw ExtensionKitHostError.remoteError(res.errorMessage ?? "flow_step_failed")
        }
        return try JSONDecoder().decode([PluginFlowItem].self, from: data)
    }

    public func executeQuickCommand(commandID: String) async throws {
        let res = try await sendEnvelope(command: .executeCommand, targetID: commandID)
        if !res.succeeded {
            throw ExtensionKitHostError.remoteError(res.errorMessage ?? "command_failed")
        }
    }

    public func executeShortcut(actionID: String) async throws {
        let res = try await sendEnvelope(command: .executeShortcut, targetID: actionID)
        if !res.succeeded {
            throw ExtensionKitHostError.remoteError(res.errorMessage ?? "shortcut_failed")
        }
    }

    public func searchWorkspace(query: String, mistEnabled: Bool) async -> [PluginSearchResult] {
        guard declaredContributionPoints.contains(.workspaceSearch), !mistEnabled else { return [] }
        let payload = try? JSONEncoder().encode(query)
        guard let res = try? await sendEnvelope(command: .searchWorkspace, payload: payload),
              res.succeeded, let data = res.payloadJSON else { return [] }
        return (try? JSONDecoder().decode([PluginSearchResult].self, from: data)) ?? []
    }

    public func openSearchResult(_ result: PluginSearchResult) async {
        _ = try? await sendEnvelope(command: .executeCommand, targetID: result.id)
    }

    public func renderToolboxTool(
        toolID: String,
        fieldValues: [String: PluginSettingValue]
    ) async -> JadeDeclarativeViewSnapshot {
        let payload = try? JSONEncoder().encode(fieldValues)
        if let res = try? await sendEnvelope(command: .renderToolboxTool, targetID: toolID, payload: payload),
           res.succeeded, let data = res.payloadJSON,
           let decoded = try? JSONDecoder().decode(JadeDeclarativeViewSnapshot.self, from: data) {
            return decoded
        }
        let toolIcon = contributions.toolboxTools
            .first(where: { $0.id == toolID })?
            .iconName
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let manifestIcon = manifest.iconName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let fallbackIcon = [toolIcon, manifestIcon]
            .compactMap { value -> String? in
                guard let value, !value.isEmpty else { return nil }
                return value
            }
            .first ?? "plugins"
        return JadeDeclarativeViewSnapshot(title: toolID, iconName: fallbackIcon, nodes: [])
    }

    public func handleToolboxAction(_ event: JadeDeclarativeActionEvent) async -> JadeDeclarativeViewSnapshot? {
        let payload = try? JSONEncoder().encode(event)
        guard let res = try? await sendEnvelope(command: .handleToolboxAction, targetID: event.actionID, payload: payload),
              res.succeeded, let data = res.payloadJSON else { return nil }
        return try? JSONDecoder().decode(JadeDeclarativeViewSnapshot.self, from: data)
    }

    public func renderIslandWidget(
        widgetID: String,
        size: IslandWidgetSize,
        isCompartment: Bool,
        fieldValues: [String: PluginSettingValue]
    ) async -> JadeDeclarativeViewSnapshot {
        struct RenderRequest: Codable {
            let widgetID: String
            let size: IslandWidgetSize
            let isCompartment: Bool
            let fieldValues: [String: PluginSettingValue]
        }
        let payload = try? JSONEncoder().encode(
            RenderRequest(widgetID: widgetID, size: size, isCompartment: isCompartment, fieldValues: fieldValues)
        )
        if let res = try? await sendEnvelope(command: .renderIslandWidget, targetID: widgetID, payload: payload),
           res.succeeded, let data = res.payloadJSON,
           let decoded = try? JSONDecoder().decode(JadeDeclarativeViewSnapshot.self, from: data) {
            return decoded
        }
        let desc = islandWidgets.first { $0.id == widgetID }
        let titleKey = desc?.displayNameKey ?? manifest.displayNameKey
        let iconName = desc?.iconName ?? manifest.iconName ?? "plugins"
        return JadeDeclarativeViewSnapshot(
            title: titleKey,
            iconName: iconName,
            nodes: [.emptyState(id: "\(widgetID).empty", iconName: iconName, title: titleKey, subtitle: nil)]
        )
    }

    public func handleIslandWidgetAction(
        _ event: JadeDeclarativeActionEvent,
        widgetID: String,
        size: IslandWidgetSize,
        isCompartment: Bool
    ) async -> JadeDeclarativeViewSnapshot? {
        struct ActionRequest: Codable {
            let event: JadeDeclarativeActionEvent
            let widgetID: String
            let size: IslandWidgetSize
            let isCompartment: Bool
        }
        let payload = try? JSONEncoder().encode(
            ActionRequest(event: event, widgetID: widgetID, size: size, isCompartment: isCompartment)
        )
        guard let res = try? await sendEnvelope(command: .handleIslandWidgetAction, targetID: widgetID, payload: payload),
              res.succeeded, let data = res.payloadJSON else { return nil }
        return try? JSONDecoder().decode(JadeDeclarativeViewSnapshot.self, from: data)
    }

    public func islandLiveWingSnapshot(widgetID: String) async -> IslandWidgetLiveWingSnapshot? {
        guard let desc = islandWidgets.first(where: { $0.id == widgetID && $0.supportsDormantLiveWing }),
              let res = try? await sendEnvelope(command: .islandLiveWingSnapshot, targetID: widgetID, payload: nil),
              res.succeeded, let data = res.payloadJSON,
              let decoded = try? JSONDecoder().decode(IslandWidgetLiveWingSnapshot.self, from: data) else {
            return nil
        }
        return IslandWidgetLiveWingSnapshot(
            widgetID: desc.id,
            iconName: decoded.iconName.isEmpty ? desc.iconName : decoded.iconName,
            leftLabel: decoded.leftLabel,
            rightLabel: decoded.rightLabel,
            badgeCount: decoded.badgeCount,
            priority: min(19, max(0, decoded.priority))
        )
    }

    public func applyAssetTransform(transformID: String, asset: WeaveAsset) async throws -> PluginAssetTransformOutput {
        let payload = try JSONEncoder().encode(asset.readableText ?? "")
        let res = try await sendEnvelope(command: .applyAssetTransform, targetID: transformID, payload: payload)
        guard res.succeeded, let data = res.payloadJSON,
              let text = try? JSONDecoder().decode(String.self, from: data) else {
            throw ExtensionKitHostError.remoteError(res.errorMessage ?? "transform_failed")
        }
        return .text(text)
    }

    public func executeMenuBarItem(itemID: String) async throws {
        let res = try await sendEnvelope(command: .executeMenuBarItem, targetID: itemID)
        if !res.succeeded {
            throw ExtensionKitHostError.remoteError(res.errorMessage ?? "menubar_failed")
        }
    }

    public func diagnosticMetrics() async -> [String: String] {
        var metrics = ["processState": processState.rawValue, "interruptions": "\(interruptionCount)"]
        if let res = try? await sendEnvelope(command: .diagnosticMetrics),
           res.succeeded, let data = res.payloadJSON,
           let remote = try? JSONDecoder().decode([String: String].self, from: data) {
            for (k, v) in remote { metrics[k] = v }
        }
        return metrics
    }

    public func handleDeepLink(_ request: PluginDeepLinkRequest) async throws -> PluginDeepLinkResponse {
        let payload = try JSONEncoder().encode(request)
        let res = try await sendEnvelope(command: .handleDeepLink, targetID: request.action, payload: payload)
        guard res.succeeded else {
            throw ExtensionKitHostError.remoteError(res.errorMessage ?? "deeplink_failed")
        }
        if let data = res.payloadJSON,
           let decoded = try? JSONDecoder().decode(PluginDeepLinkResponse.self, from: data) {
            return decoded
        }
        return PluginDeepLinkResponse(succeeded: true)
    }
}
