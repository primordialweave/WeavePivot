import Foundation
import UniformTypeIdentifiers
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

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
    private var currentCallUserInitiated = false
    private var callInFlight = false
    private var callWaiters: [CheckedContinuation<Void, Never>] = []
    private var pendingEventCount = 0
    private var eventChainTask: Task<Void, Never>?
    private static let maxPendingEvents = 32
    private static let activateExecutionTimeoutSeconds: TimeInterval = 4
    private static let workerBootstrapTimeoutSeconds: TimeInterval = 10

    init(pluginID: String, scriptSource: String, defaultIconName: String = "plugins") {
        self.pluginID = pluginID
        self.scriptSource = scriptSource
        let trimmed = defaultIconName.trimmingCharacters(in: .whitespacesAndNewlines)
        self.defaultIconName = trimmed.isEmpty ? "plugins" : trimmed
    }

    func activate(context: PluginContext) async throws {
        if let existing = worker {
            await existing.terminate()
            worker = nil
        }
        if let settingsBroker = context.services?.settings {
            self.settingsCache = await settingsBroker.allValues()
        } else {
            self.settingsCache = [:]
        }
        do {
            worker = try await startWorker(context: context)
            activeContext = context
        } catch {
            if let existing = worker {
                await existing.terminate()
            }
            worker = nil
            throw Self.runtimeError(from: error, method: "activate", timeoutSeconds: Self.activateExecutionTimeoutSeconds)
        }
    }

    func deactivate() async {
        if let worker {
            await WeaveBoundaryDiagnostics.runAsync(domain: .jsc, operation: "runtime.stopWorker") {
                try await worker.request(command: "stop", payload: Data("{}".utf8), timeoutSeconds: 1)
            }
            await worker.terminate()
        }
        self.worker = nil
        self.activeContext = nil
        self.settingsCache = [:]
        self.currentCallUserInitiated = false
        self.eventChainTask?.cancel()
        self.eventChainTask = nil
        self.pendingEventCount = 0
    }

    func updateCachedSetting(key: String, value: PluginSettingValue?) async {
        await acquireCallSlot()
        defer {
            currentCallUserInitiated = false
            releaseCallSlot()
        }
        if let value {
            settingsCache[key] = value
        } else {
            settingsCache.removeValue(forKey: key)
        }
        guard let worker else { return }
        let rawValue: Any = value.flatMap(Self.jsFriendlyValue) ?? NSNull()
        let valueJSON = WeaveBoundaryDiagnostics.run(domain: .jsc, operation: "runtime.encodeSettingValue") {
            try Self.jsonString(rawValue)
        } ?? "null"
        guard let payload = WeaveBoundaryDiagnostics.run(
            domain: .jsc,
            operation: "runtime.encodeSettingPayload",
            { try Self.jsonData(["key": key, "valueJSON": valueJSON, "userInitiated": true]) }
        ) else { return }
        let timeoutSeconds: TimeInterval = activeContext?.hasCapability(.networkOutbound) == true ? 18 : 5
        currentCallUserInitiated = true
        do {
            _ = try await worker.request(command: "settingChanged", payload: payload, timeoutSeconds: timeoutSeconds)
        } catch {
            WeaveBoundaryDiagnostics.record(error, domain: .jsc, operation: "runtime.notifySettingChanged")
            await worker.terminate()
            self.worker = nil
        }
    }

    private func acquireCallSlot() async {
        if !callInFlight {
            callInFlight = true
            return
        }
        await withCheckedContinuation { continuation in
            callWaiters.append(continuation)
        }
    }

    private func releaseCallSlot() {
        if let next = callWaiters.first {
            callWaiters.removeFirst()
            next.resume()
        } else {
            callInFlight = false
        }
    }

    func callJSON(method: String, arguments: [Any] = [], userInitiated: Bool) async throws -> Data? {
        await acquireCallSlot()
        defer {
            currentCallUserInitiated = false
            releaseCallSlot()
        }
        guard let context = activeContext else {
            throw JSCPluginRuntimeError.pluginInactive
        }
        let worker = try await readyWorker(context: context)
        let timeoutSeconds: TimeInterval = context.hasCapability(.networkOutbound) ? 18 : 10
        let payload = try Self.jsonData([
            "method": method,
            "argumentsJSON": Self.jsonString(arguments),
            "userInitiated": userInitiated
        ])
        currentCallUserInitiated = userInitiated
        do {
            guard let result = try await worker.request(command: "callJSON", payload: payload, timeoutSeconds: timeoutSeconds) else {
                return nil
            }
            return Data(result.utf8)
        } catch {
            await worker.terminate()
            self.worker = nil
            throw Self.runtimeError(from: error, method: method, timeoutSeconds: timeoutSeconds)
        }
    }

    func callVoid(method: String, arguments: [Any] = [], userInitiated: Bool) async throws {
        await acquireCallSlot()
        defer {
            currentCallUserInitiated = false
            releaseCallSlot()
        }
        guard let context = activeContext else {
            throw JSCPluginRuntimeError.pluginInactive
        }
        let worker = try await readyWorker(context: context)
        let timeoutSeconds: TimeInterval = context.hasCapability(.networkOutbound) ? 18 : 10
        let payload = try Self.jsonData([
            "method": method,
            "argumentsJSON": Self.jsonString(arguments),
            "userInitiated": userInitiated
        ])
        currentCallUserInitiated = userInitiated
        do {
            _ = try await worker.request(command: "callVoid", payload: payload, timeoutSeconds: timeoutSeconds)
        } catch {
            await worker.terminate()
            self.worker = nil
            throw Self.runtimeError(from: error, method: method, timeoutSeconds: timeoutSeconds)
        }
    }

    private func isHostUserInitiatedActive() -> Bool {
        currentCallUserInitiated
    }

    private func enqueueWorkerEvent(
        _ event: JSCWorkerEvent,
        pluginID: String,
        services: PluginContextServices?
    ) {
        guard pendingEventCount < Self.maxPendingEvents else { return }
        pendingEventCount += 1
        let previous = eventChainTask
        eventChainTask = Task { [weak self] in
            await previous?.value
            await self?.handle(event: event, pluginID: pluginID, services: services)
            await self?.finishWorkerEvent()
        }
    }

    private func finishWorkerEvent() {
        pendingEventCount = max(0, pendingEventCount - 1)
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
            if let existing = worker {
                await existing.terminate()
            }
            worker = nil
            throw Self.runtimeError(from: error, method: "activate", timeoutSeconds: Self.activateExecutionTimeoutSeconds)
        }
    }

    private func startWorker(context: PluginContext) async throws -> JSCWorkerProcessClient {
        let services = context.services
        let client = JSCWorkerProcessClient(
            pluginID: pluginID,
            eventHandler: { [weak self] event in
                Task {
                    await self?.enqueueWorkerEvent(event, pluginID: context.pluginID, services: services)
                }
            },
            hostCallHandler: { [weak self] method, payloadJSON in
                let hostUserInitiated = await self?.isHostUserInitiatedActive() ?? false
                return await Self.handleHostCall(
                    method: method,
                    payloadJSON: payloadJSON,
                    services: services,
                    hostUserInitiated: hostUserInitiated
                )
            }
        )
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
        do {
            _ = try await client.request(
                command: "activate",
                payload: payload,
                timeoutSeconds: Self.activateExecutionTimeoutSeconds,
                bootstrapTimeoutSeconds: Self.workerBootstrapTimeoutSeconds
            )
            return client
        } catch {
            await client.terminate()
            throw error
        }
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

    private static func handleHostCall(
        method: String,
        payloadJSON: String?,
        services: PluginContextServices?,
        hostUserInitiated: Bool
    ) async -> Result<String?, any Error> {
        let args: [String: Any]
        if let payloadJSON,
           let data = payloadJSON.data(using: .utf8),
           let parsed = WeaveBoundaryDiagnostics.runOptional(
            domain: .jsc,
            operation: "hostCall.decodeArguments",
            { try JSONSerialization.jsonObject(with: data) as? [String: Any] }
           ) {
            args = parsed
        } else {
            args = [:]
        }

        switch method {
        case "isNetworkEnabled":
            let enabled = await services?.network?.isNetworkEnabled() ?? false
            return .success(enabled ? "true" : "false")

        case "hasSecret":
            guard let key = args["key"] as? String else {
                return .success("false")
            }
            let exists = await services?.secrets?.hasSecret(forKey: key) ?? false
            return .success(exists ? "true" : "false")

        case "requestCurrentLocation":
            // Security boundary (`P1-4`): NEVER allow background or activation-time location reads.
            guard hostUserInitiated else {
                return .success(encodeFetchError(
                    code: PluginLocationError.userInteractionRequired.code,
                    message: "Location access requires explicit user interaction."
                ))
            }
            guard let locationBroker = services?.location else {
                return .success(encodeFetchError(
                    code: PluginLocationError.unavailable.code,
                    message: "Location service unavailable."
                ))
            }
            do {
                let reading = try await locationBroker.requestCurrentLocation(isUserInitiated: hostUserInitiated)
                var obj: [String: Any] = [
                    "ok": true,
                    "latitude": reading.latitude,
                    "longitude": reading.longitude
                ]
                if let city = reading.city, !city.isEmpty { obj["city"] = city }
                if let region = reading.region, !region.isEmpty { obj["region"] = region }
                if let country = reading.country, !country.isEmpty { obj["country"] = country }
                if let data = WeaveBoundaryDiagnostics.run(
                    domain: .jsc,
                    operation: "hostCall.encodeLocationReading",
                    { try JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys]) }
                ),
                   let text = String(data: data, encoding: .utf8) {
                    return .success(text)
                }
                return .success(encodeFetchError(code: "unavailable", message: "Failed to encode location."))
            } catch let error as PluginLocationError {
                return .success(encodeFetchError(code: error.code, message: error.code))
            } catch {
                return .success(encodeFetchError(code: PluginLocationError.unavailable.code, message: error.localizedDescription))
            }

        case "fetch":
            guard let network = services?.network else {
                return .success(encodeFetchError(code: "networkDisabledByUser", message: PluginNetworkError.networkDisabledByUser.localizedDescription))
            }
            guard let urlString = args["url"] as? String,
                  let url = URL(string: urlString) else {
                return .success(encodeFetchError(code: "invalidURL", message: PluginNetworkError.invalidURL.localizedDescription))
            }
            let methodRaw = (args["method"] as? String ?? "GET").uppercased()
            let httpMethod = PluginHTTPMethod(rawValue: methodRaw) ?? .get
            let headers = args["headers"] as? [String: String] ?? [:]
            let bodyData = (args["body"] as? String).map { Data($0.utf8) }
            let timeout = args["timeoutSeconds"] as? Double ?? 10
            // Security boundary (`P1-4`): NEVER trust `isUserInitiated` claimed by the worker process.
            let request = PluginHTTPRequest(
                url: url,
                method: httpMethod,
                headers: headers,
                body: bodyData,
                timeoutSeconds: timeout,
                isUserInitiated: hostUserInitiated
            )
            do {
                let response = try await network.send(request)
                let obj: [String: Any] = [
                    "ok": true,
                    "status": response.statusCode,
                    "headers": response.headers,
                    "body": response.bodyUTF8 ?? response.body.base64EncodedString(),
                    "finalHost": response.finalHost,
                    "durationMs": response.durationMs
                ]
                if let data = WeaveBoundaryDiagnostics.run(
                    domain: .jsc,
                    operation: "hostCall.encodeFetchResponse",
                    { try JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys]) }
                ),
                   let text = String(data: data, encoding: .utf8) {
                    return .success(text)
                }
                return .success(encodeFetchError(code: "transportFailed", message: "Failed to encode response."))
            } catch let error as PluginNetworkError {
                return .success(encodeFetchError(code: networkErrorCode(error), message: error.localizedDescription))
            } catch {
                return .success(encodeFetchError(code: "transportFailed", message: error.localizedDescription))
            }

        default:
            return .failure(JSCPluginRuntimeError.jsException("Unknown host call '\(method)'."))
        }
    }

    private static func encodeFetchError(code: String, message: String) -> String {
        let obj: [String: Any] = ["ok": false, "code": code, "error": message]
        if let data = WeaveBoundaryDiagnostics.run(
            domain: .jsc,
            operation: "hostCall.encodeFetchError",
            { try JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys]) }
        ),
           let text = String(data: data, encoding: .utf8) {
            return text
        }
        return #"{"ok":false,"code":"transportFailed","error":"Network error"}"#
    }

    private static func networkErrorCode(_ error: PluginNetworkError) -> String {
        switch error {
        case .networkDisabledByUser: "networkDisabledByUser"
        case .safeModeBlocked: "safeModeBlocked"
        case .blockedByMistShield: "blockedByMistShield"
        case .backgroundRequestDisallowed: "backgroundRequestDisallowed"
        case .invalidURL: "invalidURL"
        case .httpsRequired: "httpsRequired"
        case .domainNotAuthorized: "domainNotAuthorized"
        case .ssrfBlocked: "ssrfBlocked"
        case .redirectToUnauthorizedHost: "redirectToUnauthorizedHost"
        case .requestBodyTooLarge: "requestBodyTooLarge"
        case .responseBodyTooLarge: "responseBodyTooLarge"
        case .rateLimitExceeded: "rateLimitExceeded"
        case .secretNotFound: "secretNotFound"
        case .cancelled: "cancelled"
        case .transportFailed: "transportFailed"
        }
    }

    private func handle(
        event: JSCWorkerEvent,
        pluginID: String,
        services: PluginContextServices?
    ) async {
        switch event.event {
        case "log":
            let level = PluginLogLevel(rawValue: (event.level ?? "info").lowercased()) ?? .info
            services?.logger?.log(level, event.message ?? "")
        case "toast":
            let tone = PluginFeedbackTone(rawValue: (event.tone ?? "info").lowercased()) ?? .info
            await services?.feedback?.showToast(message: event.message ?? "", tone: tone)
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
            await services?.wings?.submitClaim(claim)
        case "withdrawWings":
            await services?.wings?.withdrawAllClaims()
        case "settingSet":
            guard let key = event.key else { return }
            let value = Self.pluginSettingValue(from: event.valueJSON)
            if let value {
                settingsCache[key] = value
            } else {
                settingsCache.removeValue(forKey: key)
            }
            await WeaveBoundaryDiagnostics.runAsync(domain: .jsc, operation: "event.setSetting") {
                try await services?.settings?.setValue(value, forKey: key)
            }
        case "storageWrite":
            guard let path = event.path else { return }
            await WeaveBoundaryDiagnostics.runAsync(domain: .jsc, operation: "event.writeStorageFile") {
                try await services?.dataDirectory?.writeFile(Data((event.text ?? "").utf8), relativePath: path)
            }
        default:
            break
        }
    }

    private static func pluginSettingValue(from json: String?) -> PluginSettingValue? {
        guard let json,
              let data = json.data(using: .utf8),
              let value = WeaveBoundaryDiagnostics.run(
                domain: .jsc,
                operation: "event.decodeSettingValue",
                { try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) }
              ) else { return nil }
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
    ControlCenterContributing,
    ClipboardPolicyContributing,
    DiagnosticContributing,
    DeepLinkContributing,
    ScheduledRefreshProviding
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
    public var controlCenterControls: [ControlCenterControlDescriptor] {
        contributions.controlCenterControls.compactMap { $0.sanitizedForExternalPlugin(ownerPluginID: manifest.id) }
    }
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

        let data: Data
        do {
            data = try POSIXAtomicFileStore.readRegularFile(
                fileName: "index.js",
                inDirectory: bundleURL,
                maxBytes: Int64(maxScriptBytes)
            )
        } catch POSIXAtomicFileStoreError.fileTooLarge(let size) {
            throw JSCPluginRuntimeError.scriptTooLarge(Int(size))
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

    public func performScheduledRefresh() async -> Bool {
        guard let data = await WeaveBoundaryDiagnostics.runAsyncOptional(
            domain: .jsc,
            operation: "runtime.callScheduledRefresh",
            {
                try await sandbox.callJSON(method: "onScheduledRefresh", arguments: [], userInitiated: false)
            }
        ) else {
            return false
        }
        return decodeJSON(Bool.self, from: data, operation: "runtime.decodeScheduledRefresh") ?? false
    }

    private func decodeJSON<T: Decodable>(_ type: T.Type, from data: Data, operation: String) -> T? {
        WeaveBoundaryDiagnostics.run(domain: .jsc, operation: operation) {
            try JSONDecoder().decode(type, from: data)
        }
    }

    public func handleIslandDrop(urls: [URL], typeIdentifiers: [String]) async throws -> String? {
        let names = urls.map(\.lastPathComponent)
        guard let data = try await sandbox.callJSON(method: "handleIslandDrop", arguments: [names, typeIdentifiers], userInitiated: true) else {
            return nil
        }
        return decodeJSON(String.self, from: data, operation: "runtime.decodeIslandDropResult")
    }

    public func renderHubView(
        searchQuery: String,
        fieldValues: [String: PluginSettingValue]
    ) async -> JadeDeclarativeViewSnapshot {
        let encodedFields = Self.jsonObject(for: fieldValues)
        if let data = await WeaveBoundaryDiagnostics.runAsyncOptional(domain: .jsc, operation: "runtime.callRenderHubView", {
            try await sandbox.callJSON(method: "renderHubView", arguments: [searchQuery, encodedFields], userInitiated: false)
        }),
           let decoded = decodeJSON(JadeDeclarativeViewSnapshot.self, from: data, operation: "runtime.decodeRenderHubView") {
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
        guard let data = await WeaveBoundaryDiagnostics.runAsyncOptional(domain: .jsc, operation: "runtime.callHubAction", {
            try await sandbox.callJSON(method: "handleHubAction", arguments: [event.actionID, encoded], userInitiated: true)
        }) else {
            return nil
        }
        return decodeJSON(JadeDeclarativeViewSnapshot.self, from: data, operation: "runtime.decodeHubAction")
    }

    public func renderIslandWidget(
        widgetID: String,
        size: IslandWidgetSize,
        isCompartment: Bool,
        fieldValues: [String: PluginSettingValue]
    ) async -> JadeDeclarativeViewSnapshot {
        await renderIslandWidget(
            widgetID: widgetID,
            size: size,
            mode: .live,
            isCompartment: isCompartment,
            fieldValues: fieldValues
        )
    }

    public func renderIslandWidget(
        widgetID: String,
        size: IslandWidgetSize,
        mode: IslandWidgetRenderMode,
        isCompartment: Bool,
        fieldValues: [String: PluginSettingValue]
    ) async -> JadeDeclarativeViewSnapshot {
        let encodedFields = Self.jsonObject(for: fieldValues)
        let renderContext: [String: Any] = [
            "family": size.rawValue,
            "mode": mode.rawValue,
            "isCompartment": isCompartment,
            "fieldValues": encodedFields
        ]
        if let data = await WeaveBoundaryDiagnostics.runAsyncOptional(
            domain: .jsc,
            operation: "runtime.callRenderIslandWidget",
            {
                try await sandbox.callJSON(
                    method: "renderIslandWidget",
                    arguments: [widgetID, size.rawValue, isCompartment, encodedFields, renderContext],
                    userInitiated: false
                )
            }
        ),
           let decoded = decodeJSON(JadeDeclarativeViewSnapshot.self, from: data, operation: "runtime.decodeRenderIslandWidget") {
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
        guard let data = await WeaveBoundaryDiagnostics.runAsyncOptional(
            domain: .jsc,
            operation: "runtime.callIslandWidgetAction",
            {
                try await sandbox.callJSON(
                    method: "handleIslandWidgetAction",
                    arguments: [event.actionID, widgetID, size.rawValue, isCompartment, encodedFields],
                    userInitiated: true
                )
            }
        ) else {
            return nil
        }
        return decodeJSON(JadeDeclarativeViewSnapshot.self, from: data, operation: "runtime.decodeIslandWidgetAction")
    }

    public func islandLiveWingSnapshot(widgetID: String) async -> IslandWidgetLiveWingSnapshot? {
        guard let desc = islandWidgets.first(where: { $0.id == widgetID && $0.supportsDormantLiveWing }),
              let data = await WeaveBoundaryDiagnostics.runAsyncOptional(
                domain: .jsc,
                operation: "runtime.callIslandLiveWingSnapshot",
                { try await sandbox.callJSON(method: "islandLiveWingSnapshot", arguments: [widgetID], userInitiated: false) }
              ),
              let decoded = decodeJSON(IslandWidgetLiveWingSnapshot.self, from: data, operation: "runtime.decodeIslandLiveWingSnapshot") else {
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
        try await sandbox.callVoid(method: "executeDeskContextAction", arguments: [actionID, payload], userInitiated: true)
    }

    public func executeFlowStep(
        stepID: String,
        inputs: [PluginFlowItem],
        parameters: [String: PluginSettingValue]
    ) async throws -> [PluginFlowItem] {
        let inputPayload = inputs.map { item -> [String: Any] in
            let itemData = WeaveBoundaryDiagnostics.run(domain: .jsc, operation: "runtime.readFlowInputPayload") {
                try item.readPayloadData()
            } ?? item.data
            return [
                "kind": item.kind.rawValue,
                "text": item.text ?? String(decoding: itemData, as: UTF8.self),
                "stem": item.stem,
                "fileExtension": item.fileExtension
            ]
        }
        let paramPayload = Self.jsonObject(for: parameters)
        guard let data = try await sandbox.callJSON(method: "executeFlowStep", arguments: [stepID, inputPayload, paramPayload], userInitiated: true) else {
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
        try await sandbox.callVoid(method: "executeQuickCommand", arguments: [commandID], userInitiated: true)
    }

    public func executeShortcut(actionID: String) async throws {
        try await sandbox.callVoid(method: "executeShortcut", arguments: [actionID], userInitiated: true)
    }

    public func searchWorkspace(query: String, mistEnabled: Bool) async -> [PluginSearchResult] {
        guard declaredContributionPoints.contains(.workspaceSearch), !mistEnabled else { return [] }
        guard let data = await WeaveBoundaryDiagnostics.runAsyncOptional(
            domain: .jsc,
            operation: "runtime.callSearchWorkspace",
            { try await sandbox.callJSON(method: "searchWorkspace", arguments: [query], userInitiated: false) }
        ) else {
            return []
        }
        return decodeJSON([PluginSearchResult].self, from: data, operation: "runtime.decodeSearchWorkspace") ?? []
    }

    public func openSearchResult(_ result: PluginSearchResult) async {
        await WeaveBoundaryDiagnostics.runAsync(domain: .jsc, operation: "runtime.openSearchResult") {
            try await sandbox.callVoid(method: "openSearchResult", arguments: [result.id], userInitiated: true)
        }
    }

    public func renderToolboxTool(
        toolID: String,
        fieldValues: [String: PluginSettingValue]
    ) async -> JadeDeclarativeViewSnapshot {
        let encoded = Self.jsonObject(for: fieldValues)
        if let data = await WeaveBoundaryDiagnostics.runAsyncOptional(
            domain: .jsc,
            operation: "runtime.callRenderToolboxTool",
            { try await sandbox.callJSON(method: "renderToolboxTool", arguments: [toolID, encoded], userInitiated: false) }
        ),
           let decoded = decodeJSON(JadeDeclarativeViewSnapshot.self, from: data, operation: "runtime.decodeRenderToolboxTool") {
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
        guard let data = await WeaveBoundaryDiagnostics.runAsyncOptional(
            domain: .jsc,
            operation: "runtime.callToolboxAction",
            {
                try await sandbox.callJSON(
                    method: "handleToolboxAction",
                    arguments: [event.surfaceID, event.actionID, encoded],
                    userInitiated: true
                )
            }
        ) else {
            return nil
        }
        return decodeJSON(JadeDeclarativeViewSnapshot.self, from: data, operation: "runtime.decodeToolboxAction")
    }

    public func applyAssetTransform(transformID: String, asset: WeaveAsset) async throws -> PluginAssetTransformOutput {
        let text = asset.readableText ?? ""
        guard let data = try await sandbox.callJSON(method: "applyAssetTransform", arguments: [transformID, text], userInitiated: true),
              let transformed = decodeJSON(String.self, from: data, operation: "runtime.decodeAssetTransformResult") else {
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
        try await sandbox.callVoid(method: "executeContextSuggestion", arguments: [suggestion.id], userInitiated: true)
    }

    public func executeMenuBarItem(itemID: String) async throws {
        try await sandbox.callVoid(method: "executeMenuBarItem", arguments: [itemID], userInitiated: true)
    }

    public func controlCenterState(
        for controlID: String,
        size: ControlCenterTileSize,
        mistEnabled: Bool
    ) async -> ControlCenterControlState {
        guard declaredContributionPoints.contains(.controlCenter) else {
            return ControlCenterControlState(controlID: controlID, isEnabled: false)
        }
        if let desc = controlCenterControls.first(where: { $0.id == controlID }), mistEnabled && desc.isSensitive {
            return .mistRedacted(controlID: controlID)
        }
        guard let data = await WeaveBoundaryDiagnostics.runAsyncOptional(
            domain: .jsc,
            operation: "runtime.callControlCenterState",
            {
                try await sandbox.callJSON(
                    method: "controlCenterState",
                    arguments: [controlID, size.rawValue, mistEnabled],
                    userInitiated: false
                )
            }
        ),
              let decoded = decodeJSON(ControlCenterControlState.self, from: data, operation: "runtime.decodeControlCenterState") else {
            return ControlCenterControlState(controlID: controlID)
        }
        return decoded
    }

    public func performControlCenterAction(
        _ action: ControlCenterControlAction,
        controlID: String,
        size: ControlCenterTileSize
    ) async throws -> ControlCenterControlState? {
        guard declaredContributionPoints.contains(.controlCenter) else {
            throw JSCPluginRuntimeError.invalidReturnPayload("performControlCenterAction")
        }
        let actionPayload: [String: Any] = switch action {
        case .trigger:
            ["type": "trigger"]
        case .setBool(let value):
            ["type": "setBool", "value": value]
        case .setSlider(let value):
            ["type": "setSlider", "value": min(1.0, max(0.0, value))]
        case .selectDetailOption(let optionID):
            ["type": "selectDetailOption", "optionID": optionID]
        case .declarativeEvent(let event):
            [
                "type": "declarativeEvent",
                "surfaceID": event.surfaceID,
                "actionID": event.actionID,
                "fieldValues": Self.jsonObject(for: event.fieldValues)
            ]
        }
        guard let data = try await sandbox.callJSON(
            method: "performControlCenterAction",
            arguments: [controlID, actionPayload, size.rawValue],
            userInitiated: true
        ) else {
            return nil
        }
        return decodeJSON(ControlCenterControlState.self, from: data, operation: "runtime.decodeControlCenterActionResult")
    }

    public func diagnosticMetrics() async -> [String: String] {
        guard declaredContributionPoints.contains(.diagnostic),
              let data = await WeaveBoundaryDiagnostics.runAsyncOptional(
                domain: .jsc,
                operation: "runtime.callDiagnosticMetrics",
                { try await sandbox.callJSON(method: "diagnosticMetrics", userInitiated: false) }
              ) else {
            return [:]
        }
        return decodeJSON([String: String].self, from: data, operation: "runtime.decodeDiagnosticMetrics") ?? [:]
    }

    public func handleDeepLink(_ request: PluginDeepLinkRequest) async throws -> PluginDeepLinkResponse {
        guard let data = try await sandbox.callJSON(
            method: "handleDeepLink",
            arguments: [request.action, request.parameters],
            userInitiated: true
        ) else {
            return PluginDeepLinkResponse(succeeded: true, message: nil)
        }
        let decoder = JSONDecoder()
        do {
            return try decoder.decode(PluginDeepLinkResponse.self, from: data)
        } catch {
            do {
                let msg = try decoder.decode(String.self, from: data)
                return PluginDeepLinkResponse(succeeded: true, message: msg)
            } catch let stringDecodeError {
                WeaveBoundaryDiagnostics.record(
                    stringDecodeError,
                    domain: .jsc,
                    operation: "runtime.handleDeepLink.decodeResponse"
                )
                return PluginDeepLinkResponse(succeeded: true, message: nil)
            }
        }
    }

    private static func loadContributionsManifest(from bundleURL: URL) -> ExternalPluginContributionsManifest {
        guard let data = WeaveBoundaryDiagnostics.run(
                domain: .jsc,
                operation: "runtime.readContributions",
                suppressNotFound: true,
                {
                    try POSIXAtomicFileStore.readRegularFile(
                        fileName: "contributions.json",
                        inDirectory: bundleURL,
                        maxBytes: 256 * 1024
                    )
                }
              ),
              let decoded = WeaveBoundaryDiagnostics.run(
                domain: .jsc,
                operation: "runtime.decodeContributions",
                { try JSONDecoder().decode(ExternalPluginContributionsManifest.self, from: data) }
              ) else {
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
