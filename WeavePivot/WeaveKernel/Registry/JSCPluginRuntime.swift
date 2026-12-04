import Foundation
import UniformTypeIdentifiers

public enum JSCPluginRuntimeError: Error, Equatable, Sendable {
    case invalidBundle([PluginPackageIssue])
    case scriptUnreadable(String)
    case scriptTooLarge(Int)
    case vmUnavailable
    case jsException(String)
    case invalidReturnPayload(String)
    case pluginInactive
    case executionTimedOut(method: String, seconds: TimeInterval)
}

/// Parent-side controller for a killable JavaScript worker process.
private actor JSCScriptSandboxActor {
    private let pluginID: String
    private let scriptSource: String
    private let defaultIconName: String
    private var worker: JSCWorkerProcessClient?
    private var activeContext: PluginContext?
    private var settingsCache: [String: PluginSettingValue] = [:]

    init(pluginID: String, scriptSource: String, defaultIconName: String = "plugins") {
        self.pluginID = pluginID
        self.scriptSource = scriptSource
        let trimmed = defaultIconName.trimmingCharacters(in: .whitespacesAndNewlines)
        self.defaultIconName = trimmed.isEmpty ? "plugins" : trimmed
    }

    func activate(context: PluginContext) async throws {
        if let settingsBroker = context.services?.settings {
            self.settingsCache = await settingsBroker.allValues()
        } else {
            self.settingsCache = [:]
        }
        do {
            worker = try await startWorker(context: context)
            activeContext = context
        } catch {
            worker = nil
            throw Self.runtimeError(from: error, method: "activate", timeoutSeconds: 5)
        }
    }

    func deactivate() async {
        if let worker {
            _ = try? await worker.request(command: "stop", payload: Data("{}".utf8), timeoutSeconds: 1)
            await worker.terminate()
        }
        self.worker = nil
        self.activeContext = nil
        self.settingsCache = [:]
    }

    func updateCachedSetting(key: String, value: PluginSettingValue?) async {
        if let value {
            settingsCache[key] = value
        } else {
            settingsCache.removeValue(forKey: key)
        }
        guard let worker else { return }
        let rawValue: Any = value.flatMap(Self.jsFriendlyValue) ?? NSNull()
        let valueJSON = (try? Self.jsonString(rawValue)) ?? "null"
        guard let payload = try? Self.jsonData(["key": key, "valueJSON": valueJSON]) else { return }
        do {
            _ = try await worker.request(command: "settingChanged", payload: payload, timeoutSeconds: 2)
        } catch {
            self.worker = nil
        }
    }

    func callJSON(method: String, arguments: [Any] = []) async throws -> Data? {
        guard let context = activeContext else {
            throw JSCPluginRuntimeError.pluginInactive
        }
        let worker = try await readyWorker(context: context)
        let payload = try Self.jsonData([
            "method": method,
            "argumentsJSON": Self.jsonString(arguments)
        ])
        do {
            guard let result = try await worker.request(command: "callJSON", payload: payload, timeoutSeconds: 10) else {
                return nil
            }
            return Data(result.utf8)
        } catch {
            self.worker = nil
            throw Self.runtimeError(from: error, method: method, timeoutSeconds: 10)
        }
    }

    func callVoid(method: String, arguments: [Any] = []) async throws {
        guard let context = activeContext else {
            throw JSCPluginRuntimeError.pluginInactive
        }
        let worker = try await readyWorker(context: context)
        let payload = try Self.jsonData([
            "method": method,
            "argumentsJSON": Self.jsonString(arguments)
        ])
        do {
            _ = try await worker.request(command: "callVoid", payload: payload, timeoutSeconds: 10)
        } catch {
            self.worker = nil
            throw Self.runtimeError(from: error, method: method, timeoutSeconds: 10)
        }
    }

    private static func jsFriendlyValue(_ value: PluginSettingValue?) -> Any? {
        guard let value else { return NSNull() }
        switch value {
        case .bool(let b): return b
        case .string(let s): return s
        case .integer(let i): return i
        case .double(let d): return d
        case .stringList(let list): return list
        }
    }

    private func readyWorker(context: PluginContext) async throws -> JSCWorkerProcessClient {
        if let worker { return worker }
        do {
            let restarted = try await startWorker(context: context)
            worker = restarted
            return restarted
        } catch {
            worker = nil
            throw Self.runtimeError(from: error, method: "activate", timeoutSeconds: 4)
        }
    }

    private func startWorker(context: PluginContext) async throws -> JSCWorkerProcessClient {
        let services = context.services
        let client = JSCWorkerProcessClient(pluginID: pluginID) { event in
            Self.handle(event: event, pluginID: context.pluginID, services: services)
        }
        let settings = Dictionary(uniqueKeysWithValues: settingsCache.map { ($0.key, Self.jsFriendlyValue($0.value)) })
        let payload = try Self.jsonData([
            "pluginID": pluginID,
            "source": scriptSource,
            "defaultIconName": defaultIconName,
            "capabilities": context.grantedCapabilities.union(context.optionalGrantedCapabilities)
                .map(\.rawValue)
                .sorted(),
            "settingsJSON": Self.jsonString(settings)
        ])
        _ = try await client.request(command: "activate", payload: payload, timeoutSeconds: 4)
        return client
    }

    private static func jsonData(_ value: [String: Any]) throws -> Data {
        try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys])
    }

    private static func jsonString(_ value: Any) throws -> String {
        let data = try JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed, .sortedKeys])
        guard let string = String(data: data, encoding: .utf8) else {
            throw JSCPluginRuntimeError.invalidReturnPayload("request")
        }
        return string
    }

    private static func runtimeError(from error: Error, method: String, timeoutSeconds: TimeInterval) -> Error {
        if let workerError = error as? JSCWorkerRequestTimeoutError {
            return JSCPluginRuntimeError.executionTimedOut(method: method, seconds: workerError.seconds)
        }
        return JSCPluginRuntimeError.jsException(error.localizedDescription)
    }

    private static func handle(
        event: JSCWorkerEvent,
        pluginID: String,
        services: PluginContextServices?
    ) {
        switch event.event {
        case "log":
            let level = PluginLogLevel(rawValue: (event.level ?? "info").lowercased()) ?? .info
            services?.logger?.log(level, event.message ?? "")
        case "toast":
            let tone = PluginFeedbackTone(rawValue: (event.tone ?? "info").lowercased()) ?? .info
            Task { await services?.feedback?.showToast(message: event.message ?? "", tone: tone) }
        case "submitWing":
            let side = PluginWingSide(rawValue: (event.side ?? "right").lowercased()) ?? .right
            let priority = PluginWingPriority(rawValue: event.priority ?? 0) ?? .ambient
            let claim = PluginWingClaim(
                id: event.id ?? "\(pluginID).wing",
                side: side,
                priority: priority,
                label: event.label ?? "",
                symbolName: event.symbol ?? "plugins"
            )
            Task { await services?.wings?.submitClaim(claim) }
        case "withdrawWings":
            Task { await services?.wings?.withdrawAllClaims() }
        case "settingSet":
            guard let key = event.key else { return }
            let value = pluginSettingValue(from: event.valueJSON)
            Task { try? await services?.settings?.setValue(value, forKey: key) }
        case "storageWrite":
            guard let path = event.path else { return }
            Task { try? await services?.dataDirectory?.writeFile(Data((event.text ?? "").utf8), relativePath: path) }
        default:
            break
        }
    }

    private static func pluginSettingValue(from json: String?) -> PluginSettingValue? {
        guard let json,
              let data = json.data(using: .utf8),
              let value = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else { return nil }
        if value is NSNull { return nil }
        if let string = value as? String { return .string(string) }
        if let strings = value as? [String] { return .stringList(strings) }
        if let number = value as? NSNumber {
            if CFGetTypeID(number) == CFBooleanGetTypeID() { return .bool(number.boolValue) }
            let double = number.doubleValue
            if double.rounded() == double, double >= Double(Int32.min), double <= Double(Int32.max) {
                return .integer(number.intValue)
            }
            return .double(double)
        }
        return nil
    }
}

/// First-class sandboxed `JavaScriptCore` `.weaveplugin` adapter (`ADR-016`, `ADR-022`).
/// Runs offline without Node/WebView, renders purely via `JadeDeclarativeViewSnapshot`, and exposes only
/// contribution points explicitly declared in the bundle's `contributions.json`.
public final class JSCSandboxedPlugin: @unchecked Sendable,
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
    PluginSettingsObserving,
    WorkspaceSearchContributing,
    ToolboxToolContributing,
    AssetTransformContributing,
    ContextSuggestionContributing,
    MenuBarContributing,
    ClipboardPolicyContributing,
    DiagnosticContributing,
    DeepLinkContributing
{
    public static let maxScriptBytes = 1024 * 1024

    public let manifest: PluginManifest
    public let bundleURL: URL
    public let contributions: ExternalPluginContributionsManifest
    public let stringCatalog: PluginStringCatalog
    public let declaredContributionPoints: Set<PluginContributionPoint>

    private let sandbox: JSCScriptSandboxActor

    public var islandWingSlotID: String { contributions.islandWingSlotID ?? "\(manifest.id).wing" }
    public var acceptedDropTypeIdentifiers: [String] { contributions.acceptedDropTypeIdentifiers }
    public var islandPanelActions: [QuickCommandDescriptor] { contributions.islandPanelActions }
    public var islandWidgets: [IslandWidgetDescriptor] {
        contributions.islandWidgets.compactMap { $0.sanitizedForExternalPlugin(ownerPluginID: manifest.id) }
    }
    public var sidebarItem: HubSidebarDescriptor {
        contributions.sidebarItem ?? HubSidebarDescriptor(id: manifest.id, titleKey: manifest.displayNameKey, iconName: manifest.iconName ?? "plugins", order: 90)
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
            order: 90,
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
        allowedCapabilitiesByTier: [PluginTier: Set<PluginCapability>] = CapabilityPolicy.default.allowedByTier
    ) throws -> JSCSandboxedPlugin {
        let report = PluginPackageValidator.validate(
            bundleURL: bundleURL,
            currentKernelVersion: currentKernelVersion,
            allowedCapabilitiesByTier: allowedCapabilitiesByTier
        )
        guard report.isValid, let manifest = report.manifest, manifest.tier == .jscScript else {
            throw JSCPluginRuntimeError.invalidBundle(report.issues)
        }

        let scriptURL = bundleURL.appendingPathComponent("index.js", isDirectory: false)
        let data: Data
        do {
            data = try Data(contentsOf: scriptURL)
        } catch {
            throw JSCPluginRuntimeError.scriptUnreadable(error.localizedDescription)
        }
        guard data.count <= maxScriptBytes else {
            throw JSCPluginRuntimeError.scriptTooLarge(data.count)
        }
        let source = String(decoding: data, as: UTF8.self)

        let contributions = Self.loadContributionsManifest(from: bundleURL)
        let catalog = PluginStringCatalog.load(
            from: bundleURL.appendingPathComponent("Localizable.xcstrings", isDirectory: false)
        )
        return JSCSandboxedPlugin(
            manifest: manifest,
            bundleURL: bundleURL,
            scriptSource: source,
            contributions: contributions,
            stringCatalog: catalog
        )
    }

    public init(
        manifest: PluginManifest,
        bundleURL: URL,
        scriptSource: String,
        contributions: ExternalPluginContributionsManifest = ExternalPluginContributionsManifest(),
        stringCatalog: PluginStringCatalog = PluginStringCatalog()
    ) {
        self.manifest = manifest
        self.bundleURL = bundleURL
        self.contributions = contributions
        self.stringCatalog = stringCatalog
        self.declaredContributionPoints = contributions.declaredPoints
        self.sandbox = JSCScriptSandboxActor(
            pluginID: manifest.id,
            scriptSource: scriptSource,
            defaultIconName: manifest.iconName ?? "plugins"
        )
    }

    public func activate(context: PluginContext) async throws {
        try await sandbox.activate(context: context)
    }

    public func deactivate() async {
        await sandbox.deactivate()
    }

    public func localizedString(forKey key: String, languageCode: String) -> String? {
        stringCatalog.string(forKey: key, languageCode: languageCode)
    }

    public func handleSettingChanged(key: String, value: PluginSettingValue?) async {
        await sandbox.updateCachedSetting(key: key, value: value)
    }

    public func handleIslandDrop(urls: [URL], typeIdentifiers: [String]) async throws -> String? {
        let names = urls.map(\.lastPathComponent)
        guard let data = try await sandbox.callJSON(method: "handleIslandDrop", arguments: [names, typeIdentifiers]) else {
            return nil
        }
        return try? JSONDecoder().decode(String.self, from: data)
    }

    public func renderHubView(
        searchQuery: String,
        fieldValues: [String: PluginSettingValue]
    ) async -> JadeDeclarativeViewSnapshot {
        let encodedFields = Self.jsonObject(for: fieldValues)
        if let data = try? await sandbox.callJSON(method: "renderHubView", arguments: [searchQuery, encodedFields]),
           let decoded = try? JSONDecoder().decode(JadeDeclarativeViewSnapshot.self, from: data) {
            return decoded
        }
        return JadeDeclarativeViewSnapshot(
            title: manifest.displayNameKey,
            iconName: manifest.iconName ?? "plugins",
            nodes: [.emptyState(id: "\(manifest.id).empty", iconName: manifest.iconName, title: manifest.displayNameKey, subtitle: nil)]
        )
    }

    public func handleHubAction(_ event: JadeDeclarativeActionEvent) async -> JadeDeclarativeViewSnapshot? {
        let encoded = Self.jsonObject(for: event.fieldValues)
        guard let data = try? await sandbox.callJSON(method: "handleHubAction", arguments: [event.actionID, encoded]) else {
            return nil
        }
        return try? JSONDecoder().decode(JadeDeclarativeViewSnapshot.self, from: data)
    }

    public func renderIslandWidget(
        widgetID: String,
        size: IslandWidgetSize,
        isCompartment: Bool,
        fieldValues: [String: PluginSettingValue]
    ) async -> JadeDeclarativeViewSnapshot {
        let encodedFields = Self.jsonObject(for: fieldValues)
        if let data = try? await sandbox.callJSON(
            method: "renderIslandWidget",
            arguments: [widgetID, size.rawValue, isCompartment, encodedFields]
        ),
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
        let encodedFields = Self.jsonObject(for: event.fieldValues)
        guard let data = try? await sandbox.callJSON(
            method: "handleIslandWidgetAction",
            arguments: [event.actionID, widgetID, size.rawValue, isCompartment, encodedFields]
        ) else {
            return nil
        }
        return try? JSONDecoder().decode(JadeDeclarativeViewSnapshot.self, from: data)
    }

    public func islandLiveWingSnapshot(widgetID: String) async -> IslandWidgetLiveWingSnapshot? {
        guard let desc = islandWidgets.first(where: { $0.id == widgetID && $0.supportsDormantLiveWing }),
              let data = try? await sandbox.callJSON(method: "islandLiveWingSnapshot", arguments: [widgetID]),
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

    public func executeDeskContextAction(actionID: String, assets: [WeaveAsset]) async throws {
        let payload = assets.map { asset -> [String: Any] in
            ["id": asset.id.uuidString, "kind": asset.kind.rawValue, "text": asset.readableText ?? ""]
        }
        try await sandbox.callVoid(method: "executeDeskContextAction", arguments: [actionID, payload])
    }

    public func executeFlowStep(
        stepID: String,
        inputs: [PluginFlowItem],
        parameters: [String: PluginSettingValue]
    ) async throws -> [PluginFlowItem] {
        let inputPayload = inputs.map { item -> [String: Any] in
            [
                "kind": item.kind.rawValue,
                "text": item.text ?? String(decoding: item.data, as: UTF8.self),
                "stem": item.stem,
                "fileExtension": item.fileExtension
            ]
        }
        let paramPayload = Self.jsonObject(for: parameters)
        guard let data = try await sandbox.callJSON(method: "executeFlowStep", arguments: [stepID, inputPayload, paramPayload]) else {
            return inputs
        }
        struct RawFlowItem: Decodable {
            let kind: AssetKind?
            let text: String?
            let stem: String?
            let fileExtension: String?
        }
        let rawItems = try JSONDecoder().decode([RawFlowItem].self, from: data)
        return rawItems.map { raw in
            let text = raw.text ?? ""
            return PluginFlowItem(
                kind: raw.kind ?? .text,
                data: Data(text.utf8),
                text: text,
                stem: raw.stem ?? "output",
                fileExtension: raw.fileExtension ?? "txt"
            )
        }
    }

    public func executeQuickCommand(commandID: String) async throws {
        try await sandbox.callVoid(method: "executeQuickCommand", arguments: [commandID])
    }

    public func executeShortcut(actionID: String) async throws {
        try await sandbox.callVoid(method: "executeShortcut", arguments: [actionID])
    }

    public func searchWorkspace(query: String, mistEnabled: Bool) async -> [PluginSearchResult] {
        guard declaredContributionPoints.contains(.workspaceSearch), !mistEnabled else { return [] }
        guard let data = try? await sandbox.callJSON(method: "searchWorkspace", arguments: [query]) else {
            return []
        }
        return (try? JSONDecoder().decode([PluginSearchResult].self, from: data)) ?? []
    }

    public func openSearchResult(_ result: PluginSearchResult) async {
        try? await sandbox.callVoid(method: "openSearchResult", arguments: [result.id])
    }

    public func renderToolboxTool(
        toolID: String,
        fieldValues: [String: PluginSettingValue]
    ) async -> JadeDeclarativeViewSnapshot {
        let encoded = Self.jsonObject(for: fieldValues)
        if let data = try? await sandbox.callJSON(method: "renderToolboxTool", arguments: [toolID, encoded]),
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
        let encoded = Self.jsonObject(for: event.fieldValues)
        guard let data = try? await sandbox.callJSON(
            method: "handleToolboxAction",
            arguments: [event.surfaceID, event.actionID, encoded]
        ) else {
            return nil
        }
        return try? JSONDecoder().decode(JadeDeclarativeViewSnapshot.self, from: data)
    }

    public func applyAssetTransform(transformID: String, asset: WeaveAsset) async throws -> PluginAssetTransformOutput {
        let text = asset.readableText ?? ""
        guard let data = try await sandbox.callJSON(method: "applyAssetTransform", arguments: [transformID, text]),
              let transformed = try? JSONDecoder().decode(String.self, from: data) else {
            throw JSCPluginRuntimeError.invalidReturnPayload("applyAssetTransform")
        }
        return .text(transformed)
    }

    public func evaluateContextSuggestions(for context: PluginSuggestionContext) -> [PluginContextSuggestion] {
        // Pure synchronous path: JSC scripts expose async evaluation through commands/search;
        // synchronous UI suggestion passes remain non-blocking unless cached.
        []
    }

    public func executeContextSuggestion(_ suggestion: PluginContextSuggestion) async throws {
        try await sandbox.callVoid(method: "executeContextSuggestion", arguments: [suggestion.id])
    }

    public func executeMenuBarItem(itemID: String) async throws {
        try await sandbox.callVoid(method: "executeMenuBarItem", arguments: [itemID])
    }

    public func diagnosticMetrics() async -> [String: String] {
        guard declaredContributionPoints.contains(.diagnostic),
              let data = try? await sandbox.callJSON(method: "diagnosticMetrics") else {
            return [:]
        }
        return (try? JSONDecoder().decode([String: String].self, from: data)) ?? [:]
    }

    public func handleDeepLink(_ request: PluginDeepLinkRequest) async throws -> PluginDeepLinkResponse {
        guard let data = try await sandbox.callJSON(
            method: "handleDeepLink",
            arguments: [request.action, request.parameters]
        ) else {
            return PluginDeepLinkResponse(succeeded: true, message: nil)
        }
        if let decoded = try? JSONDecoder().decode(PluginDeepLinkResponse.self, from: data) {
            return decoded
        }
        if let msg = try? JSONDecoder().decode(String.self, from: data) {
            return PluginDeepLinkResponse(succeeded: true, message: msg)
        }
        return PluginDeepLinkResponse(succeeded: true, message: nil)
    }

    private static func loadContributionsManifest(from bundleURL: URL) -> ExternalPluginContributionsManifest {
        let url = bundleURL.appendingPathComponent("contributions.json", isDirectory: false)
        guard let values = try? url.resourceValues(forKeys: [.isSymbolicLinkKey, .fileSizeKey]),
              values.isSymbolicLink != true,
              (values.fileSize ?? 0) <= 256 * 1024,
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(ExternalPluginContributionsManifest.self, from: data) else {
            return ExternalPluginContributionsManifest()
        }
        return decoded
    }

    private static func jsonObject(for values: [String: PluginSettingValue]) -> [String: Any] {
        var out: [String: Any] = [:]
        for (key, value) in values {
            switch value {
            case .bool(let b): out[key] = b
            case .string(let s): out[key] = s
            case .integer(let i): out[key] = i
            case .double(let d): out[key] = d
            case .stringList(let list): out[key] = list
            }
        }
        return out
    }
}
