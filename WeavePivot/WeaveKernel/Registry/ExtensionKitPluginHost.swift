import Foundation
import os
import Security
import UniformTypeIdentifiers
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif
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
    case controlCenterState
    case performControlCenterAction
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

/// Host-mediated reverse XPC callback verbs issued by an isolated `.appex` process (`ADR-026`).
/// All outbound HTTP and Keychain secret checks route through the host's `PluginNetworkGateway` & `PluginSecretStore`.
public enum ExtensionKitHostCallbackKind: String, Codable, Sendable, Equatable {
    case networkFetch
    case hasSecret
    case isNetworkEnabled
}

public struct ExtensionKitHostCallbackRequest: Codable, Sendable, Equatable {
    public let requestID: UUID
    public let pluginID: String
    public let kind: ExtensionKitHostCallbackKind
    public let payloadJSON: Data?

    public init(
        requestID: UUID = UUID(),
        pluginID: String,
        kind: ExtensionKitHostCallbackKind,
        payloadJSON: Data? = nil
    ) {
        self.requestID = requestID
        self.pluginID = pluginID
        self.kind = kind
        self.payloadJSON = payloadJSON
    }
}

public struct ExtensionKitHostCallbackResponse: Codable, Sendable, Equatable {
    public let requestID: UUID
    public let succeeded: Bool
    public let payloadJSON: Data?
    public let errorCode: String?
    public let errorMessage: String?

    public init(
        requestID: UUID,
        succeeded: Bool,
        payloadJSON: Data? = nil,
        errorCode: String? = nil,
        errorMessage: String? = nil
    ) {
        self.requestID = requestID
        self.succeeded = succeeded
        self.payloadJSON = payloadJSON
        self.errorCode = errorCode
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
    public let hasValidCodeSignature: Bool
    public let matchesWeaveExtensionPoint: Bool

    public init(
        appexName: String,
        bundleIdentifier: String,
        version: String,
        extensionPointIdentifier: String?,
        hasCodeSignatureDirectory: Bool,
        hasValidCodeSignature: Bool = false
    ) {
        self.appexName = appexName
        self.bundleIdentifier = bundleIdentifier
        self.version = version
        self.extensionPointIdentifier = extensionPointIdentifier
        self.hasCodeSignatureDirectory = hasCodeSignatureDirectory
        self.hasValidCodeSignature = hasValidCodeSignature
        self.matchesWeaveExtensionPoint = (extensionPointIdentifier == ExtensionKitHostConfig.extensionPointIdentifier)
    }
}

/// Offline inspector for `.appex` extension bundles inside a `.weaveplugin` container (zero code loading).
public enum ExtensionKitBundleInspector {
    public static func inspect(bundleURL: URL) throws -> ExtensionKitBundleInspection {
        let fm = FileManager.default
        let contents = WeaveBoundaryDiagnostics.run(
            domain: .xpc,
            operation: "inspector.listBundleDirectory",
            suppressNotFound: true
        ) {
            try fm.contentsOfDirectory(atPath: bundleURL.path)
        } ?? []
        guard let appexName = contents.first(where: { $0.hasSuffix(".appex") }) else {
            throw ExtensionKitHostError.missingAppexBundle
        }
        let appexURL = bundleURL.appendingPathComponent(appexName, isDirectory: true)
        if WeaveBoundaryDiagnostics.runOptional(
            domain: .xpc,
            operation: "inspector.checkAppexSymlink",
            suppressNotFound: true,
            { try appexURL.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink }
        ) == true {
            throw ExtensionKitHostError.invalidBundle([.symlinkRejected(appexName)])
        }

        let contentsURL = appexURL.appendingPathComponent("Contents", isDirectory: true)
        guard let data = WeaveBoundaryDiagnostics.run(
            domain: .xpc,
            operation: "inspector.readAppexInfoPlist",
            { try POSIXAtomicFileStore.readRegularFile(fileName: "Info.plist", inDirectory: contentsURL, maxBytes: 1_048_576) }
        ),
              let plist = WeaveBoundaryDiagnostics.runOptional(
                domain: .xpc,
                operation: "inspector.parseAppexInfoPlist",
                { try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] }
              ) else {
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
        let hasValidSig = hasCodeSig && verifyStaticCodeSignature(at: appexURL)

        return ExtensionKitBundleInspection(
            appexName: appexName,
            bundleIdentifier: bundleID,
            version: version,
            extensionPointIdentifier: extPointID,
            hasCodeSignatureDirectory: hasCodeSig,
            hasValidCodeSignature: hasValidSig
        )
    }

    private static func verifyStaticCodeSignature(at appexURL: URL) -> Bool {
        var staticCode: SecStaticCode?
        guard SecStaticCodeCreateWithPath(appexURL as CFURL, SecCSFlags(), &staticCode) == errSecSuccess,
              let code = staticCode else {
            return false
        }
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures)
        return SecStaticCodeCheckValidity(code, flags, nil) == errSecSuccess
    }
}

/// JSON-over-Data-only XPC contract implemented by an isolated `.appex` extension process (`ADR-026` Phase 3).
/// Passing raw UTF-8 JSON `Data` avoids arbitrary Objective-C `NSSecureCoding` object graph deserialization.
@objc(WeaveExtensionRemoteXPCProtocol)
public protocol WeaveExtensionRemoteXPCProtocol {
    func performRequest(_ envelopeData: Data, reply: @escaping (Data?, String?) -> Void)
}

/// Reverse JSON-over-Data-only XPC contract exported by the WeavePivot host so an `.appex`
/// invokes audited host brokers (`.networkFetch`, `.hasSecret`, `.isNetworkEnabled`) without direct sockets or Keychain access.
@objc(WeaveExtensionHostCallbackXPCProtocol)
public protocol WeaveExtensionHostCallbackXPCProtocol {
    func performHostCallback(_ callbackData: Data, reply: @escaping (Data?, String?) -> Void)
}

public typealias ExtensionKitHostCallbackHandler = @Sendable (ExtensionKitHostCallbackRequest) async -> ExtensionKitHostCallbackResponse

/// Transport abstraction isolating XPC process lifecycle so both real `ExtensionFoundation.AppExtensionProcess`
/// sessions, live `NSXPCListener.anonymous()` loopback tests, and deterministic crash-isolation stubs share one path.
public protocol ExtensionKitTransport: Sendable {
    func setHostCallbackHandler(_ handler: ExtensionKitHostCallbackHandler?) async
    func launchProcess(onInterruption: @escaping @Sendable () -> Void) async throws
    func send(_ request: ExtensionKitRequestEnvelope) async throws -> ExtensionKitResponseEnvelope
    func invalidateProcess() async
}

public extension ExtensionKitTransport {
    func setHostCallbackHandler(_ handler: ExtensionKitHostCallbackHandler?) async {
        _ = handler
    }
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
            WeaveBoundaryDiagnostics.record(error, domain: .xpc, operation: "discovery.monitorExtensions")
            return []
        }
        #else
        return []
        #endif
    }
}

/// Production bidirectional `NSXPCConnection` transport backed by `ExtensionFoundation.AppExtensionProcess`
/// or an explicit `NSXPCListenerEndpoint` (`ADR-026` Phase 3).
public actor LiveExtensionKitProcessTransport: ExtensionKitTransport {
    private let bundleIdentifier: String
    private let extensionPointID: String
    private let explicitEndpoint: NSXPCListenerEndpoint?
    private let requestTimeoutSeconds: TimeInterval
    #if canImport(ExtensionFoundation)
    private var process: AppExtensionProcess?
    #endif
    private var xpcConnection: NSXPCConnection?
    private var hostCallbackHandler: ExtensionKitHostCallbackHandler?
    private let explicitInvalidationFlag = OSAllocatedUnfairLock(initialState: false)
    private var isRunning = false

    public init(
        bundleIdentifier: String,
        extensionPointID: String = ExtensionKitHostConfig.extensionPointIdentifier,
        endpoint: NSXPCListenerEndpoint? = nil,
        requestTimeoutSeconds: TimeInterval = 18
    ) {
        self.bundleIdentifier = bundleIdentifier
        self.extensionPointID = extensionPointID
        self.explicitEndpoint = endpoint
        self.requestTimeoutSeconds = max(1, requestTimeoutSeconds)
    }

    public func setHostCallbackHandler(_ handler: ExtensionKitHostCallbackHandler?) async {
        self.hostCallbackHandler = handler
    }

    public func launchProcess(onInterruption: @escaping @Sendable () -> Void) async throws {
        explicitInvalidationFlag.withLock { $0 = false }

        if let explicitEndpoint {
            let connection = NSXPCConnection(listenerEndpoint: explicitEndpoint)
            attachXPCConnection(connection, onInterruption: onInterruption)
            self.xpcConnection = connection
            self.isRunning = true
            return
        }

        #if canImport(ExtensionFoundation)
        if let point = WeaveBoundaryDiagnostics.run(
            domain: .xpc,
            operation: "transport.openExtensionPoint",
            { try AppExtensionPoint(identifier: ExtensionKitHostConfig.extensionPointStaticIdentifier) }
        ),
           let monitor = await WeaveBoundaryDiagnostics.runAsync(
            domain: .xpc,
            operation: "transport.startExtensionMonitor",
            { try await AppExtensionPoint.Monitor(appExtensionPoint: point) }
           ),
           let matchedIdentity = monitor.identities.first(where: {
               $0.bundleIdentifier == bundleIdentifier &&
               (extensionPointID.isEmpty || $0.extensionPointIdentifier == extensionPointID)
           }) {
            let config = AppExtensionProcess.Configuration(
                appExtensionIdentity: matchedIdentity,
                onInterruption: onInterruption
            )
            let launched = try await AppExtensionProcess(configuration: config)
            let connection = try launched.makeXPCConnection()
            attachXPCConnection(connection, onInterruption: onInterruption)
            self.process = launched
            self.xpcConnection = connection
            self.isRunning = true
            return
        }
        #endif
        // Unregistered local developer `.appex` falls back to offline inspected skeleton state cleanly.
        self.isRunning = true
    }

    private func attachXPCConnection(
        _ connection: NSXPCConnection,
        onInterruption: @escaping @Sendable () -> Void
    ) {
        connection.remoteObjectInterface = NSXPCInterface(with: WeaveExtensionRemoteXPCProtocol.self)
        connection.exportedInterface = NSXPCInterface(with: WeaveExtensionHostCallbackXPCProtocol.self)
        connection.exportedObject = ExtensionKitHostCallbackXPCBridge(handler: hostCallbackHandler)
        let flag = explicitInvalidationFlag
        let fireIfUnexpected: @Sendable () -> Void = {
            let expected = flag.withLock { $0 }
            if !expected {
                onInterruption()
            }
        }
        connection.interruptionHandler = fireIfUnexpected
        connection.invalidationHandler = fireIfUnexpected
        connection.resume()
    }

    public func send(_ request: ExtensionKitRequestEnvelope) async throws -> ExtensionKitResponseEnvelope {
        guard isRunning else {
            throw ExtensionKitHostError.processNotRunning
        }

        if let connection = xpcConnection {
            return try await sendOverXPC(request, connection: connection)
        }

        // Offline inspected developer `.appex` without a registered XPC endpoint.
        switch request.command {
        case .activate, .deactivate:
            return ExtensionKitResponseEnvelope(requestID: request.requestID, succeeded: true)
        case .diagnosticMetrics:
            let metrics = WeaveBoundaryDiagnostics.run(domain: .xpc, operation: "transport.encodeSkeletonMetrics") {
                try JSONEncoder().encode(["transport": "extensionKit-skeleton", "bundleID": bundleIdentifier])
            }
            return ExtensionKitResponseEnvelope(requestID: request.requestID, succeeded: true, payloadJSON: metrics)
        default:
            return ExtensionKitResponseEnvelope(
                requestID: request.requestID,
                succeeded: false,
                errorMessage: "xpc_endpoint_not_connected"
            )
        }
    }

    private func sendOverXPC(
        _ request: ExtensionKitRequestEnvelope,
        connection: NSXPCConnection
    ) async throws -> ExtensionKitResponseEnvelope {
        let encodedRequest = try JSONEncoder().encode(request)
        let timeout = requestTimeoutSeconds
        let pluginID = request.pluginID

        final class XPCRequestGate: @unchecked Sendable {
            private let lock = OSAllocatedUnfairLock(initialState: (
                resumed: false,
                continuation: nil as CheckedContinuation<ExtensionKitResponseEnvelope, any Error>?,
                timeoutTask: nil as Task<Void, Never>?
            ))

            func install(
                continuation: CheckedContinuation<ExtensionKitResponseEnvelope, any Error>,
                timeoutTask: Task<Void, Never>
            ) -> Bool {
                lock.withLock { state in
                    if state.resumed {
                        timeoutTask.cancel()
                        return false
                    }
                    state.continuation = continuation
                    state.timeoutTask = timeoutTask
                    return true
                }
            }

            func finish(_ result: Result<ExtensionKitResponseEnvelope, any Error>) {
                let pending: (CheckedContinuation<ExtensionKitResponseEnvelope, any Error>?, Task<Void, Never>?) = lock.withLock { state in
                    if state.resumed { return (nil, nil) }
                    state.resumed = true
                    let cont = state.continuation
                    let task = state.timeoutTask
                    state.continuation = nil
                    state.timeoutTask = nil
                    return (cont, task)
                }
                pending.1?.cancel()
                pending.0?.resume(with: result)
            }
        }

        let gate = XPCRequestGate()

        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await withCheckedThrowingContinuation { continuation in
                let timeoutTask = Task {
                    do {
                        try await Task.sleep(for: .seconds(timeout))
                    } catch {
                        return
                    }
                    guard !Task.isCancelled else { return }
                    gate.finish(.failure(ExtensionKitHostError.remoteError("xpc_request_timeout")))
                }

                guard gate.install(continuation: continuation, timeoutTask: timeoutTask) else {
                    continuation.resume(throwing: CancellationError())
                    return
                }

                let proxy = connection.remoteObjectProxyWithErrorHandler { error in
                    gate.finish(.failure(ExtensionKitHostError.remoteError(error.localizedDescription)))
                } as? any WeaveExtensionRemoteXPCProtocol

                guard let proxy else {
                    gate.finish(.failure(ExtensionKitHostError.processInterrupted(pluginID: pluginID)))
                    return
                }

                proxy.performRequest(encodedRequest) { responseData, errorMessage in
                    if let errorMessage, !errorMessage.isEmpty {
                        gate.finish(.failure(ExtensionKitHostError.remoteError(errorMessage)))
                        return
                    }
                    guard let responseData,
                          let decoded = WeaveBoundaryDiagnostics.run(
                            domain: .xpc,
                            operation: "transport.decodeResponseEnvelope",
                            { try JSONDecoder().decode(ExtensionKitResponseEnvelope.self, from: responseData) }
                          ) else {
                        gate.finish(.failure(ExtensionKitHostError.invalidResponsePayload))
                        return
                    }
                    gate.finish(.success(decoded))
                }
            }
        } onCancel: {
            gate.finish(.failure(CancellationError()))
        }
    }

    public func invalidateProcess() async {
        explicitInvalidationFlag.withLock { $0 = true }
        xpcConnection?.invalidate()
        xpcConnection = nil
        #if canImport(ExtensionFoundation)
        process?.invalidate()
        process = nil
        #endif
        isRunning = false
    }
}

private final class ExtensionKitHostCallbackXPCBridge: NSObject, WeaveExtensionHostCallbackXPCProtocol, @unchecked Sendable {
    private let handler: ExtensionKitHostCallbackHandler?

    init(handler: ExtensionKitHostCallbackHandler?) {
        self.handler = handler
    }

    func performHostCallback(_ callbackData: Data, reply: @escaping (Data?, String?) -> Void) {
        guard let handler else {
            reply(nil, "host_callback_unavailable")
            return
        }
        guard let request = WeaveBoundaryDiagnostics.run(
            domain: .xpc,
            operation: "callback.decodeRequest",
            { try JSONDecoder().decode(ExtensionKitHostCallbackRequest.self, from: callbackData) }
        ) else {
            reply(nil, "invalid_callback_payload")
            return
        }
        nonisolated(unsafe) let replyBox = reply
        Task {
            let response = await handler(request)
            do {
                let encoded = try JSONEncoder().encode(response)
                replyBox(encoded, nil)
            } catch {
                replyBox(nil, error.localizedDescription)
            }
        }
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
    ControlCenterContributing,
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
    private var _activeContext: PluginContext?
    private var _activeUserInitiatedCalls: Int = 0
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
        let inspection = WeaveBoundaryDiagnostics.run(domain: .xpc, operation: "load.inspectBundle") {
            try ExtensionKitBundleInspector.inspect(bundleURL: bundleURL)
        }
        let contributions = WeaveBoundaryDiagnostics.run(
            domain: .xpc,
            operation: "load.readContributions",
            suppressNotFound: true,
            {
                try POSIXAtomicFileStore.readRegularFile(
                    fileName: "contributions.json",
                    inDirectory: bundleURL,
                    maxBytes: 256 * 1024
                )
            }
        ).flatMap { data in
            WeaveBoundaryDiagnostics.run(domain: .xpc, operation: "load.decodeContributions") {
                try JSONDecoder().decode(ExternalPluginContributionsManifest.self, from: data)
            }
        } ?? ExternalPluginContributionsManifest()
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
        await transport.setHostCallbackHandler { [weak self] callbackRequest in
            guard let self else {
                return ExtensionKitHostCallbackResponse(
                    requestID: callbackRequest.requestID,
                    succeeded: false,
                    errorCode: "processNotRunning",
                    errorMessage: "Extension host released."
                )
            }
            return await self.handleHostCallback(callbackRequest)
        }
        try await transport.launchProcess { [weak self] in
            self?.handleInterruption()
        }
        stateLock.withLock {
            _processState = .running
            _activeContext = context
            _activeUserInitiatedCalls = 0
        }
        let response: ExtensionKitResponseEnvelope
        do {
            response = try await sendEnvelope(command: .activate, targetID: pid, payload: nil, isUserInitiated: false)
        } catch {
            await cleanupAfterActivationFailure()
            throw error
        }
        guard response.succeeded else {
            await cleanupAfterActivationFailure()
            throw ExtensionKitHostError.remoteError(response.errorMessage ?? "activate_failed")
        }
    }

    private func cleanupAfterActivationFailure() async {
        await transport.invalidateProcess()
        await transport.setHostCallbackHandler(nil)
        stateLock.withLock {
            _processState = .invalidated
            _activeContext = nil
            _activeUserInitiatedCalls = 0
        }
    }

    public func deactivate() async {
        if processState == .running {
            await WeaveBoundaryDiagnostics.runAsync(domain: .xpc, operation: "host.sendDeactivate") {
                try await sendEnvelope(command: .deactivate, targetID: manifest.id, payload: nil, isUserInitiated: false)
            }
        }
        await transport.invalidateProcess()
        await transport.setHostCallbackHandler(nil)
        stateLock.withLock {
            _processState = .invalidated
            _activeContext = nil
            _activeUserInitiatedCalls = 0
        }
    }

    public func localizedString(forKey key: String, languageCode: String) -> String? {
        stringCatalog.string(forKey: key, languageCode: languageCode)
    }

    /// Executes an audited reverse host callback (`.networkFetch`, `.hasSecret`, `.isNetworkEnabled`) on behalf of the `.appex` (`ADR-026`).
    /// Never leaks raw Keychain secrets; all outbound traffic passes through `PluginNetworkGateway`.
    public func handleHostCallback(_ request: ExtensionKitHostCallbackRequest) async -> ExtensionKitHostCallbackResponse {
        let snapshot: (state: ExtensionKitProcessState, context: PluginContext?) = stateLock.withLock {
            (_processState, _activeContext)
        }
        guard request.pluginID == manifest.id else {
            return ExtensionKitHostCallbackResponse(
                requestID: request.requestID,
                succeeded: false,
                errorCode: "pluginIDMismatch",
                errorMessage: "Callback pluginID does not match extension identity."
            )
        }
        guard snapshot.state == .running, let context = snapshot.context else {
            return ExtensionKitHostCallbackResponse(
                requestID: request.requestID,
                succeeded: false,
                errorCode: "processNotRunning",
                errorMessage: "Extension process is not active."
            )
        }

        switch request.kind {
        case .isNetworkEnabled:
            let enabled = await context.services?.network?.isNetworkEnabled() ?? false
            let data = encodeXPCJSON(enabled, operation: "callback.encodeIsNetworkEnabled")
            return ExtensionKitHostCallbackResponse(requestID: request.requestID, succeeded: true, payloadJSON: data)

        case .hasSecret:
            struct SecretKeyRequest: Decodable { let key: String }
            guard let payload = request.payloadJSON,
                  let decoded = decodeXPCJSON(SecretKeyRequest.self, from: payload, operation: "callback.decodeSecretKeyRequest") else {
                return ExtensionKitHostCallbackResponse(
                    requestID: request.requestID,
                    succeeded: false,
                    errorCode: "invalidPayload",
                    errorMessage: "Missing secret key payload."
                )
            }
            let exists = await context.services?.secrets?.hasSecret(forKey: decoded.key) ?? false
            let data = encodeXPCJSON(exists, operation: "callback.encodeHasSecret")
            return ExtensionKitHostCallbackResponse(requestID: request.requestID, succeeded: true, payloadJSON: data)

        case .networkFetch:
            guard let network = context.services?.network else {
                return ExtensionKitHostCallbackResponse(
                    requestID: request.requestID,
                    succeeded: false,
                    errorCode: "networkDisabledByUser",
                    errorMessage: PluginNetworkError.networkDisabledByUser.localizedDescription
                )
            }
            guard let payload = request.payloadJSON,
                  let decodedRequest = decodeXPCJSON(PluginHTTPRequest.self, from: payload, operation: "callback.decodeNetworkRequest") else {
                return ExtensionKitHostCallbackResponse(
                    requestID: request.requestID,
                    succeeded: false,
                    errorCode: "invalidURL",
                    errorMessage: PluginNetworkError.invalidURL.localizedDescription
                )
            }
            // Security boundary (`P1-4`): NEVER trust `isUserInitiated` claimed by the untrusted `.appex`.
            // Host tracks active user-initiated envelope invocations authoritatively.
            let hostUserInitiated = stateLock.withLock { _activeUserInitiatedCalls > 0 }
            let httpRequest = PluginHTTPRequest(
                url: decodedRequest.url,
                method: decodedRequest.method,
                headers: decodedRequest.headers,
                body: decodedRequest.body,
                timeoutSeconds: decodedRequest.timeoutSeconds,
                isUserInitiated: hostUserInitiated
            )
            do {
                let response = try await network.send(httpRequest)
                let data = try JSONEncoder().encode(response)
                return ExtensionKitHostCallbackResponse(requestID: request.requestID, succeeded: true, payloadJSON: data)
            } catch let error as PluginNetworkError {
                return ExtensionKitHostCallbackResponse(
                    requestID: request.requestID,
                    succeeded: false,
                    errorCode: Self.networkErrorCode(error),
                    errorMessage: error.localizedDescription
                )
            } catch {
                return ExtensionKitHostCallbackResponse(
                    requestID: request.requestID,
                    succeeded: false,
                    errorCode: "transportFailed",
                    errorMessage: error.localizedDescription
                )
            }
        }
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

    private func handleInterruption() {
        let callback = stateLock.withLock { () -> (@Sendable (String) -> Void)? in
            _processState = .interrupted
            _interruptionCount += 1
            _activeContext = nil
            return onProcessInterrupted
        }
        callback?(manifest.id)
    }

    private func sendEnvelope(
        command: ExtensionKitXPCCommand,
        targetID: String? = nil,
        payload: Data? = nil,
        isUserInitiated: Bool = false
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
        if isUserInitiated {
            stateLock.withLock { _activeUserInitiatedCalls += 1 }
        }
        defer {
            if isUserInitiated {
                stateLock.withLock { _activeUserInitiatedCalls = max(0, _activeUserInitiatedCalls - 1) }
            }
        }
        return try await transport.send(req)
    }

    private func encodeXPCJSON<T: Encodable>(_ value: T, operation: String) -> Data? {
        WeaveBoundaryDiagnostics.run(domain: .xpc, operation: operation) {
            try JSONEncoder().encode(value)
        }
    }

    private func decodeXPCJSON<T: Decodable>(_ type: T.Type, from data: Data, operation: String) -> T? {
        WeaveBoundaryDiagnostics.run(domain: .xpc, operation: operation) {
            try JSONDecoder().decode(type, from: data)
        }
    }

    public func handleIslandDrop(urls: [URL], typeIdentifiers: [String]) async throws -> String? {
        let body = try JSONEncoder().encode(["files": urls.map(\.lastPathComponent), "types": typeIdentifiers])
        let res = try await sendEnvelope(command: .executeCommand, targetID: "islandDrop", payload: body, isUserInitiated: true)
        guard res.succeeded, let data = res.payloadJSON else { return nil }
        return decodeXPCJSON(String.self, from: data, operation: "host.decodeIslandDropResult")
    }

    public func renderHubView(
        searchQuery: String,
        fieldValues: [String: PluginSettingValue]
    ) async -> JadeDeclarativeViewSnapshot {
        struct QueryPayload: Codable { let searchQuery: String; let fieldValues: [String: PluginSettingValue] }
        let payload = encodeXPCJSON(
            QueryPayload(searchQuery: searchQuery, fieldValues: fieldValues),
            operation: "host.encodeRenderHubView"
        )
        if let res = await WeaveBoundaryDiagnostics.runAsync(domain: .xpc, operation: "host.sendRenderHubView", {
            try await sendEnvelope(command: .renderHubView, payload: payload, isUserInitiated: false)
        }),
           res.succeeded,
           let data = res.payloadJSON,
           let decoded = decodeXPCJSON(JadeDeclarativeViewSnapshot.self, from: data, operation: "host.decodeRenderHubView") {
            return decoded
        }
        return JadeDeclarativeViewSnapshot(
            title: manifest.displayNameKey,
            iconName: manifest.iconName ?? "plugins",
            nodes: [.emptyState(id: "\(manifest.id).xpc", iconName: manifest.iconName, title: manifest.displayNameKey, subtitle: nil)]
        )
    }

    public func handleHubAction(_ event: JadeDeclarativeActionEvent) async -> JadeDeclarativeViewSnapshot? {
        let payload = encodeXPCJSON(event, operation: "host.encodeHubAction")
        guard let res = await WeaveBoundaryDiagnostics.runAsync(domain: .xpc, operation: "host.sendHubAction", {
            try await sendEnvelope(command: .handleHubAction, targetID: event.actionID, payload: payload, isUserInitiated: true)
        }),
              res.succeeded, let data = res.payloadJSON else { return nil }
        return decodeXPCJSON(JadeDeclarativeViewSnapshot.self, from: data, operation: "host.decodeHubAction")
    }

    public func executeDeskContextAction(actionID: String, assets: [WeaveAsset]) async throws {
        let payload = try JSONEncoder().encode(assets.map(\.id))
        let res = try await sendEnvelope(command: .executeDeskAction, targetID: actionID, payload: payload, isUserInitiated: true)
        if !res.succeeded {
            throw ExtensionKitHostError.remoteError(res.errorMessage ?? "desk_action_failed")
        }
    }

    /// Strict wire DTO intentionally omitting `fileURL` so an untrusted `.appex` can never smuggle host filesystem paths (`P0-1`).
    private struct WireExtensionFlowItem: Decodable {
        let kind: AssetKind
        let data: Data?
        let text: String?
        let stem: String?
        let fileExtension: String?
        let metadata: [String: String]?
    }

    private static let maxWireFlowItems = 128
    private static let maxWireFlowTotalBytes = 32 * 1024 * 1024

    public func executeFlowStep(
        stepID: String,
        inputs: [PluginFlowItem],
        parameters: [String: PluginSettingValue]
    ) async throws -> [PluginFlowItem] {
        struct FlowPayload: Codable { let inputs: [PluginFlowItem]; let parameters: [String: PluginSettingValue] }
        let sanitizedInputs = inputs.map { item in
            PluginFlowItem(
                kind: item.kind,
                data: item.data,
                text: item.text,
                stem: item.stem,
                fileExtension: item.fileExtension,
                fileURL: nil,
                metadata: item.metadata
            )
        }
        let payload = try JSONEncoder().encode(FlowPayload(inputs: sanitizedInputs, parameters: parameters))
        let res = try await sendEnvelope(command: .executeFlowStep, targetID: stepID, payload: payload, isUserInitiated: true)
        guard res.succeeded, let data = res.payloadJSON else {
            throw ExtensionKitHostError.remoteError(res.errorMessage ?? "flow_step_failed")
        }
        let wireItems = try JSONDecoder().decode([WireExtensionFlowItem].self, from: data)
        guard wireItems.count <= Self.maxWireFlowItems else {
            throw ExtensionKitHostError.invalidResponsePayload
        }
        var totalBytes = 0
        var output: [PluginFlowItem] = []
        output.reserveCapacity(wireItems.count)
        for wire in wireItems {
            let itemData = wire.data ?? (wire.text.map { Data($0.utf8) } ?? Data())
            totalBytes += itemData.count
            guard totalBytes <= Self.maxWireFlowTotalBytes else {
                throw ExtensionKitHostError.invalidResponsePayload
            }
            output.append(PluginFlowItem(
                kind: wire.kind,
                data: itemData,
                text: wire.text,
                stem: wire.stem ?? "output",
                fileExtension: ManagedBlobStore.sanitizeExtension(wire.fileExtension ?? "dat"),
                fileURL: nil,
                metadata: wire.metadata ?? [:]
            ))
        }
        return output
    }

    public func executeQuickCommand(commandID: String) async throws {
        let res = try await sendEnvelope(command: .executeCommand, targetID: commandID, isUserInitiated: true)
        if !res.succeeded {
            throw ExtensionKitHostError.remoteError(res.errorMessage ?? "command_failed")
        }
    }

    public func executeShortcut(actionID: String) async throws {
        let res = try await sendEnvelope(command: .executeShortcut, targetID: actionID, isUserInitiated: true)
        if !res.succeeded {
            throw ExtensionKitHostError.remoteError(res.errorMessage ?? "shortcut_failed")
        }
    }

    public func searchWorkspace(query: String, mistEnabled: Bool) async -> [PluginSearchResult] {
        guard declaredContributionPoints.contains(.workspaceSearch), !mistEnabled else { return [] }
        let payload = encodeXPCJSON(query, operation: "host.encodeSearchWorkspace")
        guard let res = await WeaveBoundaryDiagnostics.runAsync(domain: .xpc, operation: "host.sendSearchWorkspace", {
            try await sendEnvelope(command: .searchWorkspace, payload: payload, isUserInitiated: false)
        }),
              res.succeeded, let data = res.payloadJSON else { return [] }
        return decodeXPCJSON([PluginSearchResult].self, from: data, operation: "host.decodeSearchWorkspace") ?? []
    }

    public func openSearchResult(_ result: PluginSearchResult) async {
        await WeaveBoundaryDiagnostics.runAsync(domain: .xpc, operation: "host.sendOpenSearchResult") {
            try await sendEnvelope(command: .executeCommand, targetID: result.id, isUserInitiated: true)
        }
    }

    public func renderToolboxTool(
        toolID: String,
        fieldValues: [String: PluginSettingValue]
    ) async -> JadeDeclarativeViewSnapshot {
        let payload = encodeXPCJSON(fieldValues, operation: "host.encodeRenderToolboxTool")
        if let res = await WeaveBoundaryDiagnostics.runAsync(domain: .xpc, operation: "host.sendRenderToolboxTool", {
            try await sendEnvelope(command: .renderToolboxTool, targetID: toolID, payload: payload)
        }),
           res.succeeded, let data = res.payloadJSON,
           let decoded = decodeXPCJSON(JadeDeclarativeViewSnapshot.self, from: data, operation: "host.decodeRenderToolboxTool") {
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
        let payload = encodeXPCJSON(event, operation: "host.encodeToolboxAction")
        guard let res = await WeaveBoundaryDiagnostics.runAsync(domain: .xpc, operation: "host.sendToolboxAction", {
            try await sendEnvelope(command: .handleToolboxAction, targetID: event.actionID, payload: payload, isUserInitiated: true)
        }),
              res.succeeded, let data = res.payloadJSON else { return nil }
        return decodeXPCJSON(JadeDeclarativeViewSnapshot.self, from: data, operation: "host.decodeToolboxAction")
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
        struct RenderRequest: Codable {
            let widgetID: String
            let size: IslandWidgetSize
            let mode: IslandWidgetRenderMode
            let isCompartment: Bool
            let fieldValues: [String: PluginSettingValue]
        }
        let payload = encodeXPCJSON(
            RenderRequest(widgetID: widgetID, size: size, mode: mode, isCompartment: isCompartment, fieldValues: fieldValues),
            operation: "host.encodeRenderIslandWidget"
        )
        if let res = await WeaveBoundaryDiagnostics.runAsync(domain: .xpc, operation: "host.sendRenderIslandWidget", {
            try await sendEnvelope(command: .renderIslandWidget, targetID: widgetID, payload: payload, isUserInitiated: false)
        }),
           res.succeeded, let data = res.payloadJSON,
           let decoded = decodeXPCJSON(JadeDeclarativeViewSnapshot.self, from: data, operation: "host.decodeRenderIslandWidget") {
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
        let payload = encodeXPCJSON(
            ActionRequest(event: event, widgetID: widgetID, size: size, isCompartment: isCompartment),
            operation: "host.encodeIslandWidgetAction"
        )
        guard let res = await WeaveBoundaryDiagnostics.runAsync(domain: .xpc, operation: "host.sendIslandWidgetAction", {
            try await sendEnvelope(command: .handleIslandWidgetAction, targetID: widgetID, payload: payload, isUserInitiated: true)
        }),
              res.succeeded, let data = res.payloadJSON else { return nil }
        return decodeXPCJSON(JadeDeclarativeViewSnapshot.self, from: data, operation: "host.decodeIslandWidgetAction")
    }

    public func islandLiveWingSnapshot(widgetID: String) async -> IslandWidgetLiveWingSnapshot? {
        guard let desc = islandWidgets.first(where: { $0.id == widgetID && $0.supportsDormantLiveWing }),
              let res = await WeaveBoundaryDiagnostics.runAsync(domain: .xpc, operation: "host.sendIslandLiveWingSnapshot", {
                  try await sendEnvelope(command: .islandLiveWingSnapshot, targetID: widgetID, payload: nil, isUserInitiated: false)
              }),
              res.succeeded, let data = res.payloadJSON,
              let decoded = decodeXPCJSON(IslandWidgetLiveWingSnapshot.self, from: data, operation: "host.decodeIslandLiveWingSnapshot") else {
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
        let res = try await sendEnvelope(command: .applyAssetTransform, targetID: transformID, payload: payload, isUserInitiated: true)
        guard res.succeeded, let data = res.payloadJSON,
              let text = decodeXPCJSON(String.self, from: data, operation: "host.decodeAssetTransformResult") else {
            throw ExtensionKitHostError.remoteError(res.errorMessage ?? "transform_failed")
        }
        return .text(text)
    }

    public func executeMenuBarItem(itemID: String) async throws {
        let res = try await sendEnvelope(command: .executeMenuBarItem, targetID: itemID, isUserInitiated: true)
        if !res.succeeded {
            throw ExtensionKitHostError.remoteError(res.errorMessage ?? "menubar_failed")
        }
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
        struct StateRequest: Codable {
            let controlID: String
            let size: ControlCenterTileSize
            let mistEnabled: Bool
        }
        let payload = encodeXPCJSON(
            StateRequest(controlID: controlID, size: size, mistEnabled: mistEnabled),
            operation: "host.encodeControlCenterState"
        )
        guard let res = await WeaveBoundaryDiagnostics.runAsync(domain: .xpc, operation: "host.sendControlCenterState", {
            try await sendEnvelope(command: .controlCenterState, targetID: controlID, payload: payload, isUserInitiated: false)
        }),
              res.succeeded, let data = res.payloadJSON,
              let decoded = decodeXPCJSON(ControlCenterControlState.self, from: data, operation: "host.decodeControlCenterState") else {
            return ControlCenterControlState(controlID: controlID)
        }
        return decoded
    }

    public func performControlCenterAction(
        _ action: ControlCenterControlAction,
        controlID: String,
        size: ControlCenterTileSize
    ) async throws -> ControlCenterControlState? {
        struct ActionRequest: Codable {
            let controlID: String
            let action: ControlCenterControlAction
            let size: ControlCenterTileSize
        }
        let payload = try JSONEncoder().encode(ActionRequest(controlID: controlID, action: action, size: size))
        let res = try await sendEnvelope(command: .performControlCenterAction, targetID: controlID, payload: payload, isUserInitiated: true)
        guard res.succeeded else {
            throw ExtensionKitHostError.remoteError(res.errorMessage ?? "control_center_action_failed")
        }
        guard let data = res.payloadJSON else { return nil }
        return decodeXPCJSON(ControlCenterControlState.self, from: data, operation: "host.decodeControlCenterAction")
    }

    public func diagnosticMetrics() async -> [String: String] {
        var metrics = ["processState": processState.rawValue, "interruptions": "\(interruptionCount)"]
        if let res = await WeaveBoundaryDiagnostics.runAsync(domain: .xpc, operation: "host.sendDiagnosticMetrics", {
            try await sendEnvelope(command: .diagnosticMetrics, isUserInitiated: false)
        }),
           res.succeeded, let data = res.payloadJSON,
           let remote = decodeXPCJSON([String: String].self, from: data, operation: "host.decodeDiagnosticMetrics") {
            for (k, v) in remote { metrics[k] = v }
        }
        return metrics
    }

    public func handleDeepLink(_ request: PluginDeepLinkRequest) async throws -> PluginDeepLinkResponse {
        let payload = try JSONEncoder().encode(request)
        let res = try await sendEnvelope(command: .handleDeepLink, targetID: request.action, payload: payload, isUserInitiated: true)
        guard res.succeeded else {
            throw ExtensionKitHostError.remoteError(res.errorMessage ?? "deeplink_failed")
        }
        if let data = res.payloadJSON,
           let decoded = decodeXPCJSON(PluginDeepLinkResponse.self, from: data, operation: "host.decodeDeepLinkResponse") {
            return decoded
        }
        return PluginDeepLinkResponse(succeeded: true)
    }
}
