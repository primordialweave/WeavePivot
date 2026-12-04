import Foundation
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

/// Parsed target of a `weavepivot://` deep link URL.
public enum WeaveDeepLinkRoute: Equatable, Sendable {
    case openHub(tab: String?)
    case openSettings
    case toggleIsland
    case toggleMist(enabled: Bool?)
    case pluginAction(pluginID: String, action: String, parameters: [String: String])
}

public enum PluginDeepLinkError: Error, Equatable, Sendable {
    case invalidScheme(String)
    case invalidRoute(String)
    case safeModeBlocked
    case blockedByMistShield(pluginID: String, action: String)
    case pluginNotFound(String)
    case pluginDisabledOrQuarantined(String)
    case unsupportedAction(pluginID: String, action: String)
    case executionFailed(String)
}

/// Validates and dispatches `weavepivot://` URLs and macOS `AppIntents` actions through `PluginRegistry`,
/// strictly enforcing Safe Mode, Mist Shield privacy gating, plugin enablement, and lazy activation.
public actor PluginDeepLinkRouter {
    public static let urlScheme = "weavepivot"

    private let registry: PluginRegistry
    private var mistShieldProvider: @Sendable () async -> Bool
    private var kernelRouteHandler: (@Sendable (WeaveDeepLinkRoute) async -> PluginDeepLinkResponse)?

    public init(
        registry: PluginRegistry,
        mistShieldProvider: @escaping @Sendable () async -> Bool = { false },
        kernelRouteHandler: (@Sendable (WeaveDeepLinkRoute) async -> PluginDeepLinkResponse)? = nil
    ) {
        self.registry = registry
        self.mistShieldProvider = mistShieldProvider
        self.kernelRouteHandler = kernelRouteHandler
    }

    public func setMistShieldProvider(_ provider: @escaping @Sendable () async -> Bool) {
        self.mistShieldProvider = provider
    }

    public func setKernelRouteHandler(_ handler: @escaping @Sendable (WeaveDeepLinkRoute) async -> PluginDeepLinkResponse) {
        self.kernelRouteHandler = handler
    }

    /// Pure URL parser rejecting malformed paths, traversal segments, and unknown schemes.
    public static func parse(url: URL) throws -> WeaveDeepLinkRoute {
        guard let scheme = url.scheme?.lowercased(), scheme == urlScheme else {
            throw PluginDeepLinkError.invalidScheme(url.scheme ?? "")
        }
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            throw PluginDeepLinkError.invalidRoute(url.absoluteString)
        }
        let host = (components.host ?? "").lowercased()
        let pathSegments = components.path
            .split(separator: "/", omittingEmptySubsequences: true)
            .map(String.init)
        var params: [String: String] = [:]
        for item in components.queryItems ?? [] {
            guard !item.name.isEmpty, item.name.count <= 64 else { continue }
            params[item.name] = String((item.value ?? "").prefix(2048))
        }

        switch host {
        case "hub":
            return .openHub(tab: pathSegments.first ?? params["tab"])
        case "settings":
            return .openSettings
        case "island":
            return .toggleIsland
        case "mist":
            let raw = params["enabled"]?.lowercased() ?? pathSegments.first?.lowercased()
            let enabled: Bool? = switch raw {
            case "1", "true", "on": true
            case "0", "false", "off": false
            default: nil
            }
            return .toggleMist(enabled: enabled)
        case "plugin":
            guard pathSegments.count >= 2 else {
                throw PluginDeepLinkError.invalidRoute(url.absoluteString)
            }
            let pluginID = pathSegments[0]
            let action = pathSegments[1]
            let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-_")
            guard !pluginID.isEmpty, !action.isEmpty,
                  !pluginID.contains(".."), !action.contains(".."),
                  pluginID.unicodeScalars.allSatisfy({ allowed.contains($0) }),
                  action.unicodeScalars.allSatisfy({ allowed.contains($0) }) else {
                throw PluginDeepLinkError.invalidRoute(url.absoluteString)
            }
            return .pluginAction(pluginID: pluginID, action: action, parameters: params)
        default:
            throw PluginDeepLinkError.invalidRoute(url.absoluteString)
        }
    }

    public func route(url: URL) async throws -> PluginDeepLinkResponse {
        let parsed = try Self.parse(url: url)
        return try await dispatch(parsed)
    }

    public func routePluginAction(
        pluginID: String,
        action: String,
        parameters: [String: String] = [:]
    ) async throws -> PluginDeepLinkResponse {
        try await dispatch(.pluginAction(pluginID: pluginID, action: action, parameters: parameters))
    }

    public func dispatch(_ route: WeaveDeepLinkRoute) async throws -> PluginDeepLinkResponse {
        switch route {
        case .openHub, .openSettings, .toggleIsland:
            if let kernelRouteHandler {
                return await kernelRouteHandler(route)
            }
            return PluginDeepLinkResponse(succeeded: true, message: "handled")

        case .toggleMist(let enabled):
            // Security invariant (`P1-7`): external deep links may only ENABLE Mist Shield, never disable it.
            let currentlyEnabled = await mistShieldProvider()
            if enabled == false || (enabled == nil && currentlyEnabled) {
                throw PluginDeepLinkError.blockedByMistShield(pluginID: "kernel", action: "mist")
            }
            if let kernelRouteHandler {
                return await kernelRouteHandler(.toggleMist(enabled: true))
            }
            return PluginDeepLinkResponse(succeeded: true, message: "mist_on")

        case .pluginAction(let pluginID, let action, let parameters):
            if await registry.isSafeModeActive {
                throw PluginDeepLinkError.safeModeBlocked
            }
            let mistEnabled = await mistShieldProvider()
            guard let snapshot = await registry.snapshot(id: pluginID) else {
                throw PluginDeepLinkError.pluginNotFound(pluginID)
            }
            switch snapshot.state {
            case .disabled, .quarantined, .failed:
                throw PluginDeepLinkError.pluginDisabledOrQuarantined(pluginID)
            case .registered, .activating, .active:
                break
            }

            // Pre-validate action support & Mist Shield allowlist BEFORE lazy-activating a dormant plugin (`P1-8`).
            try await registry.prevalidateDeepLink(pluginID: pluginID, action: action, mistEnabled: mistEnabled)

            switch snapshot.state {
            case .registered:
                // Lazy activate plugin on validated command/deep-link demand.
                _ = await registry.activateForEvent(.onCommand("\(pluginID).\(action)"))
                if let refreshed = await registry.snapshot(id: pluginID), !refreshed.state.isActive {
                    try await registry.activate(id: pluginID)
                }
            case .activating:
                // Join the lifecycle queue instead of dispatching while the first activation is in flight.
                try await registry.activate(id: pluginID)
            case .active:
                break
            case .disabled, .quarantined, .failed:
                throw PluginDeepLinkError.pluginDisabledOrQuarantined(pluginID)
            }

            return try await registry.executeDeepLink(
                PluginDeepLinkRequest(
                    pluginID: pluginID,
                    action: action,
                    parameters: parameters,
                    mistEnabled: mistEnabled
                )
            )
        }
    }
}
