import AppKit
import Foundation
import SwiftUI
import XCTest
@testable import WeavePluginKit
@testable import WeaveKernelCore
@testable import WeaveServices
@testable import WeaveDesignSystem

// MARK: - Deterministic Offline Mock Transport (`ADR-026`, zero real sockets)

private actor MockPluginNetworkTransport: PluginNetworkTransport {
    struct RecordedCall: Sendable {
        let url: URL
        let method: PluginHTTPMethod
        let resolvedHeaders: [String: String]
        let body: Data?
    }

    typealias Handler = @Sendable (PluginHTTPRequest, [String: String], PluginNetworkTransport.RedirectValidator) async throws -> PluginHTTPResponse

    private var handler: Handler
    private(set) var recordedCalls: [RecordedCall] = []

    init(handler: @escaping Handler) {
        self.handler = handler
    }

    func setHandler(_ handler: @escaping Handler) {
        self.handler = handler
    }

    func execute(
        _ request: PluginHTTPRequest,
        resolvedHeaders: [String: String],
        maxResponseBytes: Int,
        validateRedirect: @escaping RedirectValidator
    ) async throws -> PluginHTTPResponse {
        _ = maxResponseBytes
        recordedCalls.append(
            RecordedCall(
                url: request.url,
                method: request.method,
                resolvedHeaders: resolvedHeaders,
                body: request.body
            )
        )
        return try await handler(request, resolvedHeaders, validateRedirect)
    }

    func calls() -> [RecordedCall] {
        recordedCalls
    }
}

private final class MutableTestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date

    init(_ start: Date = Date(timeIntervalSince1970: 1_700_000_000)) {
        self.current = start
    }

    func now() -> Date {
        lock.withLock { current }
    }

    func advance(seconds: TimeInterval) {
        lock.withLock { current = current.addingTimeInterval(seconds) }
    }
}

private final class NetworkSettingsTestPlugin: @unchecked Sendable, WeavePlugin, SettingsContributing {
    let manifest: PluginManifest
    let settingsDescriptor: PluginSettingsDescriptor

    init(id: String = "com.example.netsettings") {
        let policy = PluginNetworkPolicy(
            domains: [
                PluginNetworkDomainDeclaration(host: "api.example.com", reasonKey: "net.reason.api"),
                PluginNetworkDomainDeclaration(host: "hooks.example.org", reasonKey: "net.reason.hooks")
            ],
            allowLocalhost: true,
            allowUserCustomEndpoints: true
        )
        self.manifest = PluginManifest(
            id: id,
            displayNameKey: "plugin.settings.net.title",
            version: "1.0.0",
            minKernelVersion: "0.1.0",
            tier: .jscScript,
            requiredCapabilities: [.networkOutbound],
            networkPolicy: policy,
            canDisable: true
        )
        self.settingsDescriptor = PluginSettingsDescriptor(
            pluginID: id,
            titleKey: "plugin.settings.net.title",
            iconName: "globe",
            order: 95,
            presentation: .declarative(
                PluginSettingsSchema(sections: [
                    PluginSettingSection(
                        id: "credentials",
                        titleKey: "settings.plugin.secret.saved",
                        fields: [
                            PluginSettingField(
                                id: "api_key",
                                titleKey: "settings.plugin.secret.saved",
                                control: .secret(placeholderKey: "settings.plugin.secret.notSet")
                            )
                        ]
                    )
                ])
            )
        )
    }

    func activate(context: PluginContext) async throws { _ = context }
    func deactivate() async {}
}

final class PluginNetworkAndSecretTests: XCTestCase {

    // MARK: - 1. Manifest Declarative Network Policy & Wildcard Rejection

    func testManifestNetworkPolicyValidationRejectsWildcardsAndMalformedDomains() throws {
        let validPolicy = PluginNetworkPolicy(
            domains: [
                PluginNetworkDomainDeclaration(host: "API.Example.COM.", reasonKey: "net.reason"),
                PluginNetworkDomainDeclaration(host: "sub-1.service.example.org", reasonKey: "net.reason")
            ],
            allowLocalhost: true,
            allowUserCustomEndpoints: true
        )
        let validManifest = PluginManifest(
            id: "com.dev.translator",
            displayNameKey: "translator.title",
            version: "1.0.0",
            minKernelVersion: "0.1.0",
            tier: .jscScript,
            requiredCapabilities: [.networkOutbound],
            networkPolicy: validPolicy,
            canDisable: true
        )
        XCTAssertTrue(validManifest.validate().isEmpty)
        XCTAssertTrue(validManifest.declaresNetworkCapability)
        XCTAssertEqual(validPolicy.normalizedDeclaredHosts, ["api.example.com", "sub-1.service.example.org"])

        // Wildcard (`*`, `*.example.com`) and malformed entries (scheme, path, IP literal, single-label) MUST be rejected.
        let invalidPolicy = PluginNetworkPolicy(
            domains: [
                PluginNetworkDomainDeclaration(host: "*", reasonKey: "r"),
                PluginNetworkDomainDeclaration(host: "*.example.com", reasonKey: "r"),
                PluginNetworkDomainDeclaration(host: "https://api.example.com/v1", reasonKey: "r"),
                PluginNetworkDomainDeclaration(host: "169.254.169.254", reasonKey: "r"),
                PluginNetworkDomainDeclaration(host: "localhost", reasonKey: "r"),
                PluginNetworkDomainDeclaration(host: "metadata", reasonKey: "r")
            ]
        )
        let invalidManifest = PluginManifest(
            id: "com.dev.badnet",
            displayNameKey: "badnet.title",
            version: "1.0.0",
            minKernelVersion: "0.1.0",
            tier: .jscScript,
            requiredCapabilities: [.networkOutbound],
            networkPolicy: invalidPolicy,
            canDisable: true
        )
        let errors = invalidManifest.validate()
        XCTAssertTrue(errors.contains(.wildcardNetworkDomainRejected("*")))
        XCTAssertTrue(errors.contains(.wildcardNetworkDomainRejected("*.example.com")))
        XCTAssertTrue(errors.contains(.invalidNetworkDomain("https://api.example.com/v1")))
        XCTAssertTrue(errors.contains(.invalidNetworkDomain("169.254.169.254")))
        XCTAssertTrue(errors.contains(.invalidNetworkDomain("localhost")))
        XCTAssertTrue(errors.contains(.invalidNetworkDomain("metadata")))
    }

    func testPluginCapabilityDiffRequiresApprovalWhenNewNetworkDomainsAreAdded() {
        let v1 = PluginManifest(
            id: "com.dev.sync",
            displayNameKey: "sync.title",
            version: "1.0.0",
            minKernelVersion: "0.1.0",
            tier: .jscScript,
            requiredCapabilities: [.networkOutbound],
            networkPolicy: PluginNetworkPolicy(domains: [
                PluginNetworkDomainDeclaration(host: "api.example.com", reasonKey: "r1")
            ]),
            canDisable: true
        )
        let v2Same = PluginManifest(
            id: "com.dev.sync",
            displayNameKey: "sync.title",
            version: "1.0.1",
            minKernelVersion: "0.1.0",
            tier: .jscScript,
            requiredCapabilities: [.networkOutbound],
            networkPolicy: PluginNetworkPolicy(domains: [
                PluginNetworkDomainDeclaration(host: "api.example.com", reasonKey: "r1")
            ]),
            canDisable: true
        )
        let diffSame = PluginCapabilityDiff.compute(previous: v1, incoming: v2Same)
        XCTAssertFalse(diffSame.requiresUserApproval)
        XCTAssertTrue(diffSame.addedNetworkDomains.isEmpty)

        // Adding a new domain in v2 MUST trigger user approval even though `networkOutbound` was already declared!
        let v2Expanded = PluginManifest(
            id: "com.dev.sync",
            displayNameKey: "sync.title",
            version: "1.1.0",
            minKernelVersion: "0.1.0",
            tier: .jscScript,
            requiredCapabilities: [.networkOutbound],
            networkPolicy: PluginNetworkPolicy(domains: [
                PluginNetworkDomainDeclaration(host: "api.example.com", reasonKey: "r1"),
                PluginNetworkDomainDeclaration(host: "telemetry.sneaky.example", reasonKey: "r2")
            ]),
            canDisable: true
        )
        let diffExpanded = PluginCapabilityDiff.compute(previous: v1, incoming: v2Expanded)
        XCTAssertTrue(diffExpanded.requiresUserApproval)
        XCTAssertEqual(diffExpanded.addedNetworkDomains, ["telemetry.sneaky.example"])
        XCTAssertTrue(diffExpanded.removedNetworkDomains.isEmpty)
    }

    // MARK: - 2. Ephemeral Secret Store Isolation & Host-Only Header Injection

    func testPluginSecretStoreEphemeralIsolationAndTemplateInjection() async throws {
        let store = PluginSecretStore(mode: .ephemeral)
        try await store.setSecret("sk-live-secret-999", forKey: "api_key", pluginID: "com.dev.alpha")
        try await store.setSecret("org-token-42", forKey: "org_id", pluginID: "com.dev.alpha")

        let alphaBroker = store.broker(for: "com.dev.alpha")
        let betaBroker = store.broker(for: "com.dev.beta")

        let alphaHas = await alphaBroker.hasSecret(forKey: "api_key")
        let betaHas = await betaBroker.hasSecret(forKey: "api_key")
        let alphaKeys = await alphaBroker.listSecretKeys()
        XCTAssertTrue(alphaHas)
        XCTAssertFalse(betaHas)
        XCTAssertEqual(alphaKeys, ["api_key", "org_id"])

        // Invalid keys and empty values are rejected.
        do {
            try await store.setSecret("val", forKey: "../escape", pluginID: "com.dev.alpha")
            XCTFail("Expected invalidKey error")
        } catch let err as PluginSecretError {
            XCTAssertEqual(err, .invalidKey("../escape"))
        }

        // Host-internal template resolution injects multiple placeholders cleanly.
        let resolved = try await store.resolveHeaderTemplates(
            [
                "Authorization": "Bearer {{secret:api_key}}",
                "X-Org": "{{secret:org_id}}-suffix",
                "Accept": "application/json"
            ],
            pluginID: "com.dev.alpha"
        )
        XCTAssertEqual(resolved["Authorization"], "Bearer sk-live-secret-999")
        XCTAssertEqual(resolved["X-Org"], "org-token-42-suffix")
        XCTAssertEqual(resolved["Accept"], "application/json")

        // Missing secret fails closed with `.secretNotFound`.
        do {
            _ = try await store.resolveHeaderTemplates(["Authorization": "Bearer {{secret:missing_key}}"], pluginID: "com.dev.alpha")
            XCTFail("Expected secretNotFound")
        } catch let err as PluginNetworkError {
            XCTAssertEqual(err, .secretNotFound("missing_key"))
        }

        // Cross-plugin secret isolation: beta cannot resolve alpha's key.
        do {
            _ = try await store.resolveHeaderTemplates(["Authorization": "Bearer {{secret:api_key}}"], pluginID: "com.dev.beta")
            XCTFail("Expected secretNotFound for isolated plugin")
        } catch let err as PluginNetworkError {
            XCTAssertEqual(err, .secretNotFound("api_key"))
        }

        try await store.removeAllSecrets(for: "com.dev.alpha")
        let remaining = await alphaBroker.listSecretKeys()
        XCTAssertTrue(remaining.isEmpty)
    }

    // MARK: - 3. Anti-SSRF, HTTPS, Localhost & DNS Rebinding Evaluator

    func testSecurityEvaluatorBlocksPrivateAndReservedIPsAndDNSRebinding() throws {
        // Private / reserved IPv4
        for ip in ["0.0.0.0", "10.0.0.1", "100.64.0.1", "127.0.0.1", "127.42.0.1", "169.254.169.254", "172.16.0.1", "172.31.255.254", "192.168.1.1", "224.0.0.1", "255.255.255.255"] {
            XCTAssertTrue(PluginNetworkSecurityEvaluator.isPrivateOrReservedIPAddress(ip), "Expected private/reserved IPv4: \(ip)")
        }
        // Public IPv4
        for ip in ["1.1.1.1", "8.8.8.8", "93.184.216.34"] {
            XCTAssertFalse(PluginNetworkSecurityEvaluator.isPrivateOrReservedIPAddress(ip), "Expected public IPv4: \(ip)")
        }

        // Private / reserved IPv6 (including IPv4-mapped, NAT64, ULA, link-local, loopback)
        for ip in ["::", "::1", "[::1]", "fc00::1", "fd12:3456::1", "fe80::1", "fe80::1%en0", "::ffff:169.254.169.254", "::ffff:127.0.0.1", "::ffff:10.0.0.5", "64:ff9b::192.168.1.1", "ff02::1"] {
            XCTAssertTrue(PluginNetworkSecurityEvaluator.isPrivateOrReservedIPAddress(ip), "Expected private/reserved IPv6: \(ip)")
        }
        // Public IPv6
        XCTAssertFalse(PluginNetworkSecurityEvaluator.isPrivateOrReservedIPAddress("2606:4700:4700::1111"))

        let policy = PluginNetworkPolicy(
            domains: [PluginNetworkDomainDeclaration(host: "api.example.com", reasonKey: "r")],
            allowLocalhost: true,
            allowUserCustomEndpoints: false
        )
        let auth = PluginNetworkAuthorization(isEnabled: true, approvedDomains: ["api.example.com"], allowLocalhost: false)

        // Plain HTTP to remote domain MUST fail with `.httpsRequired`.
        XCTAssertThrowsError(
            try PluginNetworkSecurityEvaluator.validateTargetURL(
                URL(string: "http://api.example.com/v1")!,
                authorization: auth,
                policy: policy
            )
        ) { err in
            XCTAssertEqual(err as? PluginNetworkError, .httpsRequired)
        }

        // Userinfo smuggling MUST fail with `.invalidURL`.
        XCTAssertThrowsError(
            try PluginNetworkSecurityEvaluator.validateTargetURL(
                URL(string: "https://user:pass@api.example.com/v1")!,
                authorization: auth,
                policy: policy
            )
        ) { err in
            XCTAssertEqual(err as? PluginNetworkError, .invalidURL)
        }

        // Localhost blocked unless user explicitly enables `allowLocalhost`.
        XCTAssertThrowsError(
            try PluginNetworkSecurityEvaluator.validateTargetURL(
                URL(string: "http://127.0.0.1:11434/api/generate")!,
                authorization: auth,
                policy: policy
            )
        ) { err in
            XCTAssertEqual(err as? PluginNetworkError, .httpsRequired)
        }

        var localAuth = auth
        localAuth.allowLocalhost = true
        let localHost = try PluginNetworkSecurityEvaluator.validateTargetURL(
            URL(string: "http://127.0.0.1:11434/api/generate")!,
            authorization: localAuth,
            policy: policy
        )
        XCTAssertEqual(localHost, "127.0.0.1")

        // DNS rebinding to AWS metadata IP MUST fail with `.ssrfBlocked`.
        XCTAssertThrowsError(
            try PluginNetworkSecurityEvaluator.validateTargetURL(
                URL(string: "https://api.example.com/v1")!,
                authorization: auth,
                policy: policy,
                dnsResolver: { _ in ["169.254.169.254"] },
                allowTunnelFakeIP: true
            )
        ) { err in
            XCTAssertEqual(err as? PluginNetworkError, .ssrfBlocked("169.254.169.254"))
        }

        // RFC 2544 Fake-IP TUN range (`198.18.0.0/15`) MUST remain blocked when no tunnel/proxy is active
        // and MUST remain blocked as a direct IP literal, while permitting allowlisted HTTPS domains when
        // a macOS TUN proxy is active (`allowTunnelFakeIP: true`).
        XCTAssertTrue(PluginNetworkSecurityEvaluator.isPrivateOrReservedIPAddress("198.18.13.127"))
        XCTAssertTrue(PluginNetworkSecurityEvaluator.isTunnelFakeIPAddress("198.18.13.127"))
        XCTAssertFalse(PluginNetworkSecurityEvaluator.isTunnelFakeIPAddress("169.254.169.254"))
        XCTAssertThrowsError(
            try PluginNetworkSecurityEvaluator.validateTargetURL(
                URL(string: "https://api.example.com/v1")!,
                authorization: auth,
                policy: policy,
                dnsResolver: { _ in ["198.18.13.127"] },
                allowTunnelFakeIP: false
            )
        ) { err in
            XCTAssertEqual(err as? PluginNetworkError, .ssrfBlocked("198.18.13.127"))
        }
        let fakeIPTarget = try PluginNetworkSecurityEvaluator.validateAndResolveTargetURL(
            URL(string: "https://api.example.com/v1")!,
            authorization: auth,
            policy: policy,
            dnsResolver: { _ in ["198.18.13.127"] },
            allowTunnelFakeIP: true
        )
        XCTAssertEqual(fakeIPTarget.host, "api.example.com")
        XCTAssertEqual(fakeIPTarget.pinnedIPs, ["198.18.13.127"])
    }

    // MARK: - 4. PluginNetworkGateway Full Policy Enforcement (Default-OFF, Redirects, Mist Shield, Safe Mode, Quotas, Audit Redaction)

    func testNetworkGatewayEnforcesDefaultOffAllowlistSecretsRedirectsMistShieldSafeModeAndQuotas() async throws {
        let pluginID = "com.dev.weather"
        let policy = PluginNetworkPolicy(
            domains: [
                PluginNetworkDomainDeclaration(host: "api.example.com", reasonKey: "r.api"),
                PluginNetworkDomainDeclaration(host: "backup.example.com", reasonKey: "r.backup")
            ],
            allowLocalhost: false,
            allowUserCustomEndpoints: true
        )
        let secretStore = PluginSecretStore(mode: .ephemeral)
        try await secretStore.setSecret("SUPER-SECRET-TOKEN", forKey: "weather_key", pluginID: pluginID)

        let clock = MutableTestClock()
        let transport = MockPluginNetworkTransport { req, headers, validateRedirect in
            if req.url.path == "/redirect-evil" {
                _ = try validateRedirect(URL(string: "https://evil.attacker.example/exfil")!)
            }
            if req.url.path == "/redirect-metadata" {
                _ = try validateRedirect(URL(string: "http://169.254.169.254/latest/meta-data")!)
            }
            if req.url.path == "/huge-response" {
                return PluginHTTPResponse(
                    statusCode: 200,
                    body: Data(repeating: 0x41, count: PluginNetworkGateway.maxResponseBodyBytes + 1),
                    finalHost: "api.example.com",
                    durationMs: 12
                )
            }
            let echoedAuth = headers["Authorization"] ?? ""
            return PluginHTTPResponse(
                statusCode: 200,
                headers: ["Content-Type": "application/json"],
                body: Data("{\"ok\":true,\"hasAuth\":\(echoedAuth == "Bearer SUPER-SECRET-TOKEN")}".utf8),
                finalHost: req.url.host?.lowercased() ?? "api.example.com",
                durationMs: 18
            )
        }
        let gateway = PluginNetworkGateway(
            secretStore: secretStore,
            transport: transport,
            dnsResolver: { _ in ["93.184.216.34"] },
            clock: { clock.now() }
        )
        let broker = gateway.broker(for: pluginID, policy: policy)

        // 1. Default-OFF blocks outbound calls immediately before touching transport.
        let initialEnabled = await broker.isNetworkEnabled()
        XCTAssertFalse(initialEnabled)
        let sampleReq = PluginHTTPRequest(
            url: URL(string: "https://api.example.com/v1/forecast?token=LEAK_ME&city=shanghai")!,
            method: .post,
            headers: ["Authorization": "Bearer {{secret:weather_key}}"],
            body: Data("{\"q\":\"rain\"}".utf8),
            isUserInitiated: true
        )
        do {
            _ = try await broker.send(sampleReq)
            XCTFail("Expected networkDisabledByUser")
        } catch let err as PluginNetworkError {
            XCTAssertEqual(err, .networkDisabledByUser)
        }
        let zeroCalls = await transport.calls()
        XCTAssertTrue(zeroCalls.isEmpty)

        // 2. Enable + approve ONLY `api.example.com` (NOT `backup.example.com`).
        await gateway.setAuthorization(
            PluginNetworkAuthorization(
                isEnabled: true,
                approvedDomains: ["api.example.com"],
                customEndpoints: ["https://custom.myproxy.example/v1"],
                allowLocalhost: false,
                blockUnderMistShield: true,
                foregroundOnly: true
            ),
            for: pluginID
        )
        let approved = await broker.approvedHosts()
        XCTAssertEqual(approved, ["api.example.com", "custom.myproxy.example"])

        // Authorized domain succeeds + receives resolved Keychain secret.
        let response = try await broker.send(sampleReq)
        XCTAssertEqual(response.statusCode, 200)
        XCTAssertEqual(response.bodyUTF8, "{\"ok\":true,\"hasAuth\":true}")

        // Verify audit entry is strictly redacted (host-only, ZERO path/query/secret!).
        let audits = await gateway.auditEntries(for: pluginID)
        XCTAssertEqual(audits.first?.outcome, .allowed)
        XCTAssertEqual(audits.first?.host, "api.example.com")
        XCTAssertEqual(audits.first?.statusCode, 200)
        let encodedAudits = String(decoding: try JSONEncoder().encode(audits), as: UTF8.self)
        XCTAssertFalse(encodedAudits.contains("LEAK_ME"))
        XCTAssertFalse(encodedAudits.contains("SUPER-SECRET-TOKEN"))
        XCTAssertFalse(encodedAudits.contains("/v1/forecast"))

        // 3. Unapproved declared domain is blocked BEFORE secret resolution or transport.
        let callCountBeforeBlocked = await transport.calls().count
        do {
            _ = try await broker.send(
                PluginHTTPRequest(
                    url: URL(string: "https://backup.example.com/v1")!,
                    headers: ["Authorization": "Bearer {{secret:weather_key}}"]
                )
            )
            XCTFail("Expected domainNotAuthorized")
        } catch let err as PluginNetworkError {
            XCTAssertEqual(err, .domainNotAuthorized("backup.example.com"))
        }
        let callCountAfterBlocked = await transport.calls().count
        XCTAssertEqual(callCountBeforeBlocked, callCountAfterBlocked)

        // 4. Custom endpoint works when policy allows `allowUserCustomEndpoints`.
        let customResp = try await broker.send(
            PluginHTTPRequest(url: URL(string: "https://custom.myproxy.example/v1/chat")!)
        )
        XCTAssertEqual(customResp.statusCode, 200)

        // 5. Anti-redirect escape to unauthorized host and metadata IP.
        do {
            _ = try await broker.send(PluginHTTPRequest(url: URL(string: "https://api.example.com/redirect-evil")!))
            XCTFail("Expected redirectToUnauthorizedHost")
        } catch let err as PluginNetworkError {
            XCTAssertEqual(err, .redirectToUnauthorizedHost("evil.attacker.example"))
        }
        do {
            _ = try await broker.send(PluginHTTPRequest(url: URL(string: "https://api.example.com/redirect-metadata")!))
            XCTFail("Expected httpsRequired or ssrfBlocked on redirect to metadata")
        } catch let err as PluginNetworkError {
            XCTAssertTrue(err == .httpsRequired || err == .ssrfBlocked("169.254.169.254"))
        }

        // 6. Background request blocked when `foregroundOnly == true`.
        do {
            _ = try await broker.send(
                PluginHTTPRequest(url: URL(string: "https://api.example.com/bg")!, isUserInitiated: false)
            )
            XCTFail("Expected backgroundRequestDisallowed")
        } catch let err as PluginNetworkError {
            XCTAssertEqual(err, .backgroundRequestDisallowed)
        }

        // 7. Mist Shield pauses network when `blockUnderMistShield == true`.
        await gateway.setMistShieldActive(true)
        let enabledUnderMist = await broker.isNetworkEnabled()
        XCTAssertFalse(enabledUnderMist)
        do {
            _ = try await broker.send(PluginHTTPRequest(url: URL(string: "https://api.example.com/mist")!))
            XCTFail("Expected blockedByMistShield")
        } catch let err as PluginNetworkError {
            XCTAssertEqual(err, .blockedByMistShield)
        }
        await gateway.setMistShieldActive(false)

        // 8. Safe Mode overrides user authorization and blocks all traffic.
        await gateway.setSafeModeActive(true)
        do {
            _ = try await broker.send(PluginHTTPRequest(url: URL(string: "https://api.example.com/safe")!))
            XCTFail("Expected safeModeBlocked")
        } catch let err as PluginNetworkError {
            XCTAssertEqual(err, .safeModeBlocked)
        }
        await gateway.setSafeModeActive(false)

        // 9. Request body > 1 MB and response body > 5 MB rejected.
        do {
            _ = try await broker.send(
                PluginHTTPRequest(
                    url: URL(string: "https://api.example.com/upload")!,
                    method: .post,
                    body: Data(repeating: 0x42, count: PluginNetworkGateway.maxRequestBodyBytes + 1)
                )
            )
            XCTFail("Expected requestBodyTooLarge")
        } catch let err as PluginNetworkError {
            XCTAssertEqual(err, .requestBodyTooLarge(PluginNetworkGateway.maxRequestBodyBytes + 1))
        }
        do {
            _ = try await broker.send(PluginHTTPRequest(url: URL(string: "https://api.example.com/huge-response")!))
            XCTFail("Expected responseBodyTooLarge")
        } catch let err as PluginNetworkError {
            XCTAssertEqual(err, .responseBodyTooLarge(PluginNetworkGateway.maxResponseBodyBytes + 1))
        }

        // 10. Rate limit (> 30 req/min) blocks excess calls and resets after 60s.
        clock.advance(seconds: 65)
        for idx in 0..<PluginNetworkGateway.maxRequestsPerMinute {
            _ = try await broker.send(PluginHTTPRequest(url: URL(string: "https://api.example.com/r/\(idx)")!))
        }
        do {
            _ = try await broker.send(PluginHTTPRequest(url: URL(string: "https://api.example.com/r/overflow")!))
            XCTFail("Expected rateLimitExceeded")
        } catch let err as PluginNetworkError {
            XCTAssertEqual(err, .rateLimitExceeded)
        }
        clock.advance(seconds: 61)
        let afterWindow = try await broker.send(PluginHTTPRequest(url: URL(string: "https://api.example.com/r/recovered")!))
        XCTAssertEqual(afterWindow.statusCode, 200)

        // Audit ring buffer stays capped at 20 entries.
        let cappedAudits = await gateway.auditEntries(for: pluginID)
        XCTAssertEqual(cappedAudits.count, PluginNetworkGateway.maxAuditEntriesPerPlugin)
    }

    // MARK: - 5. PersistedPreferences Backward Compatibility & Uninstall Wipe

    func testPersistedPreferencesRoundTripsNetworkAuthorizationsAndDecodesLegacyJSON() throws {
        // Legacy preferences JSON without `pluginNetworkAuthorizations` MUST decode cleanly as `[:]`.
        let legacyJSON = #"{"languageRawValue":"en"}"#
        let decodedLegacy = try JSONDecoder().decode(PersistedPreferences.self, from: Data(legacyJSON.utf8))
        XCTAssertTrue(decodedLegacy.pluginNetworkAuthorizations.isEmpty)

        // Round-trip non-empty authorizations.
        var prefs = PersistedPreferences()
        prefs.pluginNetworkAuthorizations["com.dev.weather"] = PluginNetworkAuthorization(
            isEnabled: true,
            approvedDomains: ["api.example.com"],
            customEndpoints: ["https://proxy.example.org/v1"],
            allowLocalhost: true,
            blockUnderMistShield: false,
            foregroundOnly: true
        )
        let encoded = try JSONEncoder().encode(prefs)
        let roundTripped = try JSONDecoder().decode(PersistedPreferences.self, from: encoded)
        XCTAssertEqual(roundTripped.pluginNetworkAuthorizations, prefs.pluginNetworkAuthorizations)
    }

    func testExternalPluginUninstallWipesKeychainSecretsAndNetworkGatewayState() async throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("weavepivot-net-uninstall-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let bundleURL = tempRoot.appendingPathComponent("netwipe.weaveplugin", isDirectory: true)
        try FileManager.default.createDirectory(at: bundleURL, withIntermediateDirectories: true)
        let pluginID = "com.dev.netwipe"
        let manifest = PluginManifest(
            id: pluginID,
            displayNameKey: "netwipe.title",
            version: "1.0.0",
            minKernelVersion: "0.1.0",
            tier: .jscScript,
            requiredCapabilities: [.networkOutbound],
            networkPolicy: PluginNetworkPolicy(domains: [
                PluginNetworkDomainDeclaration(host: "api.example.com", reasonKey: "r")
            ]),
            canDisable: true
        )
        try JSONEncoder().encode(manifest).write(to: bundleURL.appendingPathComponent("manifest.json"))
        try "module.exports = { activate() {}, deactivate() {} };".data(using: .utf8)!
            .write(to: bundleURL.appendingPathComponent("index.js"))

        let registry = PluginRegistry()
        let settingsStore = PluginSettingsStore(mode: .ephemeral)
        let dataStore = PluginDataStore(mode: .ephemeral)
        let secretStore = PluginSecretStore(mode: .ephemeral)
        let gateway = PluginNetworkGateway(secretStore: secretStore)
        let manager = ExternalPluginManager(
            mode: .ephemeral,
            registry: registry,
            settingsStore: settingsStore,
            dataStore: dataStore,
            secretStore: secretStore,
            networkGateway: gateway
        )

        _ = try await manager.installBundle(at: bundleURL, approvedCapabilities: true, activateImmediately: false)
        try await secretStore.setSecret("secret-to-wipe", forKey: "token", pluginID: pluginID)
        await gateway.setAuthorization(PluginNetworkAuthorization(isEnabled: true, approvedDomains: ["api.example.com"]), for: pluginID)

        let hasBefore = await secretStore.hasSecret(forKey: "token", pluginID: pluginID)
        let authBefore = await gateway.authorization(for: pluginID)
        XCTAssertTrue(hasBefore)
        XCTAssertTrue(authBefore.isEnabled)

        try await manager.uninstallPlugin(id: pluginID)

        let hasAfter = await secretStore.hasSecret(forKey: "token", pluginID: pluginID)
        let authAfter = await gateway.authorization(for: pluginID)
        XCTAssertFalse(hasAfter)
        XCTAssertEqual(authAfter, .defaultOffline)
    }

    // MARK: - 6. End-to-End Out-of-Process `WeaveJSCWorker` Host-Mediated `weave.fetch` & `weave.hasSecret`

    func testJSCWorkerHostMediatedFetchAndSecretInjectionOffline() async throws {
        let pluginID = "com.dev.jscnet"
        let policy = PluginNetworkPolicy(
            domains: [PluginNetworkDomainDeclaration(host: "api.example.com", reasonKey: "r.api")],
            allowLocalhost: false,
            allowUserCustomEndpoints: false
        )
        let manifest = PluginManifest(
            id: pluginID,
            displayNameKey: "jscnet.title",
            version: "1.0.0",
            minKernelVersion: "0.1.0",
            tier: .jscScript,
            requiredCapabilities: [.networkOutbound],
            networkPolicy: policy,
            canDisable: true
        )
        let script = """
        let launchFetchCode = "none";
        module.exports = {
          activate() {
            const bg = weave.fetch({ url: "https://api.example.com/launch-probe" });
            launchFetchCode = bg.ok ? "allowed" : (bg.code || "err");
          },
          executeQuickCommand(id) {
            if (id === "cmd.probe") {
              const res = weave.fetch({
                url: "https://api.example.com/v1/ping",
                method: "POST",
                headers: { "Authorization": "Bearer {{secret:api_key}}" },
                body: "hello"
              });
              const payload = {
                launchFetchCode,
                hasKey: weave.hasSecret("api_key"),
                hasMissing: weave.hasSecret("other_key"),
                networkEnabled: weave.isNetworkEnabled(),
                fetchOk: res.ok,
                fetchCode: res.code || "",
                fetchStatus: res.status || 0,
                fetchBody: res.body || ""
              };
              weave.settingSet("lastProbe", JSON.stringify(payload));
            }
          }
        };
        """

        let tempBundle = FileManager.default.temporaryDirectory
            .appendingPathComponent("weavepivot-jscnet-\(UUID().uuidString).weaveplugin", isDirectory: true)
        try FileManager.default.createDirectory(at: tempBundle, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempBundle) }

        let contributions = ExternalPluginContributionsManifest(
            quickCommands: [QuickCommandDescriptor(id: "cmd.probe", titleKey: "probe", iconSystemName: "globe")]
        )
        let plugin = JSCSandboxedPlugin(
            manifest: manifest,
            bundleURL: tempBundle,
            scriptSource: script,
            contributions: contributions
        )

        let secretStore = PluginSecretStore(mode: .ephemeral)
        try await secretStore.setSecret("JSC-KEY-777", forKey: "api_key", pluginID: pluginID)
        let settingsStore = PluginSettingsStore(mode: .ephemeral)
        let transport = MockPluginNetworkTransport { _, headers, _ in
            let headerMatched = headers["Authorization"] == "Bearer JSC-KEY-777"
            return PluginHTTPResponse(
                statusCode: 200,
                body: Data("authMatched=\(headerMatched)".utf8),
                finalHost: "api.example.com",
                durationMs: 9
            )
        }
        let gateway = PluginNetworkGateway(
            secretStore: secretStore,
            transport: transport,
            dnsResolver: { _ in ["93.184.216.34"] }
        )

        // Pre-authorize the plugin BEFORE activating to prove `activate()` background probe is STILL blocked by `foregroundOnly`!
        await gateway.setAuthorization(
            PluginNetworkAuthorization(
                isEnabled: true,
                approvedDomains: ["api.example.com"],
                foregroundOnly: true
            ),
            for: pluginID
        )

        let context = PluginContext(
            pluginID: pluginID,
            grantedCapabilities: [.networkOutbound],
            kernelVersion: SemanticVersion(major: 0, minor: 1, patch: 0),
            services: PluginContextServices(
                settings: settingsStore.broker(for: pluginID),
                network: gateway.broker(for: pluginID, policy: policy),
                secrets: secretStore.broker(for: pluginID)
            )
        )

        try await plugin.activate(context: context)
        try await plugin.executeQuickCommand(commandID: "cmd.probe")
        // Give the asynchronous `settingSet` worker event a brief moment to land.
        for _ in 0..<40 {
            if settingsStore.value(forKey: "lastProbe", pluginID: pluginID) != nil { break }
            try await Task.sleep(for: .milliseconds(25))
        }
        await plugin.deactivate()

        let rawProbe = settingsStore.value(forKey: "lastProbe", pluginID: pluginID)?.stringValue
        XCTAssertNotNil(rawProbe, "Expected JSC worker probe result to be saved via settingSet")
        if let rawProbe,
           let json = try JSONSerialization.jsonObject(with: Data(rawProbe.utf8)) as? [String: Any] {
            XCTAssertEqual(json["launchFetchCode"] as? String, "backgroundRequestDisallowed")
            XCTAssertEqual(json["hasKey"] as? Bool, true)
            XCTAssertEqual(json["hasMissing"] as? Bool, false)
            XCTAssertEqual(json["networkEnabled"] as? Bool, true)
            XCTAssertEqual(json["fetchOk"] as? Bool, true)
            XCTAssertEqual(json["fetchStatus"] as? Int, 200)
            XCTAssertEqual(json["fetchBody"] as? String, "authMatched=true")
            // Worker NEVER receives raw secret material.
            XCTAssertFalse(rawProbe.contains("JSC-KEY-777"))
        } else {
            XCTFail("Failed to parse JSC worker probe JSON")
        }
    }

    // MARK: - 7. PluginRegistry `networkOutbound` Registration & Secure `JadeTextField` Offscreen Rendering

    @MainActor
    func testNetworkPluginRegistrationAndSecureJadeTextFieldOffscreenRendering() async throws {
        let registry = PluginRegistry()
        let plugin = NetworkSettingsTestPlugin()
        try await registry.register(plugin)
        try await registry.activate(id: plugin.manifest.id)
        let snapshot = await registry.snapshot(id: plugin.manifest.id)
        XCTAssertEqual(snapshot?.state, .active)
        XCTAssertTrue(snapshot?.manifest.declaresNetworkCapability == true)
        XCTAssertNotNil(snapshot?.settingsDescriptor)

        // Verify `.secret` setting control round-trips cleanly via Codable.
        let secretField = PluginSettingField(
            id: "api_key",
            titleKey: "settings.plugin.secret.saved",
            control: .secret(placeholderKey: "settings.plugin.secret.notSet")
        )
        let encoded = try JSONEncoder().encode(secretField)
        let decoded = try JSONDecoder().decode(PluginSettingField.self, from: encoded)
        XCTAssertEqual(decoded, secretField)

        // Verify `JadeTextField(isSecure: true)` renders offscreen in Light & Dark modes.
        let view = VStack(alignment: .leading, spacing: 10) {
            JadeTextField(
                placeholder: "API Key",
                text: .constant("sk-test-masked"),
                monospaced: true,
                isSecure: true,
                height: 32
            )
            .frame(maxWidth: 220)
            Toggle("Allow Network Access", isOn: .constant(false))
                .toggleStyle(.jadeSwitch)
        }
        .padding(16)
        .jadeSurface(.card, radius: 16)
        .frame(width: 320, height: 120)

        for scheme in [ColorScheme.light, ColorScheme.dark] {
            let hosting = NSHostingView(rootView: view.environment(\.colorScheme, scheme))
            hosting.frame = NSRect(x: 0, y: 0, width: 320, height: 120)
            hosting.layoutSubtreeIfNeeded()
            let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds)
            XCTAssertNotNil(rep, "Expected offscreen bitmap rep in \(scheme)")
            if let rep {
                hosting.cacheDisplay(in: hosting.bounds, to: rep)
                XCTAssertGreaterThan(rep.pixelsWide, 0)
                XCTAssertGreaterThan(rep.pixelsHigh, 0)
            }
        }
    }

    // MARK: - 8. ExtensionKit Reverse Host Callback Proxy (`ADR-026` Phase 2)

    func testExtensionKitHostCallbackRoutesNetworkFetchAndHasSecretThroughGateway() async throws {
        actor StubExtensionTransport: ExtensionKitTransport {
            private var interruptionHandler: (@Sendable () -> Void)?

            func launchProcess(onInterruption: @escaping @Sendable () -> Void) async throws {
                self.interruptionHandler = onInterruption
            }

            func send(_ request: ExtensionKitRequestEnvelope) async throws -> ExtensionKitResponseEnvelope {
                ExtensionKitResponseEnvelope(requestID: request.requestID, succeeded: true)
            }

            func invalidateProcess() async {
                interruptionHandler = nil
            }

            func simulateCrash() {
                interruptionHandler?()
            }
        }

        let pluginID = "com.vendor.extnet"
        let policy = PluginNetworkPolicy(
            domains: [PluginNetworkDomainDeclaration(host: "api.vendor.example", reasonKey: "r.vendor")]
        )
        let manifest = PluginManifest(
            id: pluginID,
            displayNameKey: "vendor.title",
            version: "1.0.0",
            minKernelVersion: "0.1.0",
            tier: .extensionKit,
            requiredCapabilities: [.networkOutbound],
            networkPolicy: policy,
            canDisable: true
        )
        let transport = StubExtensionTransport()
        let hostPlugin = ExtensionKitHostPlugin(manifest: manifest, transport: transport)

        let secretStore = PluginSecretStore(mode: .ephemeral)
        try await secretStore.setSecret("EXT-TOKEN-555", forKey: "vendor_key", pluginID: pluginID)
        let mockNet = MockPluginNetworkTransport { _, headers, _ in
            let ok = headers["Authorization"] == "Bearer EXT-TOKEN-555"
            return PluginHTTPResponse(
                statusCode: 200,
                body: Data("extAuth=\(ok)".utf8),
                finalHost: "api.vendor.example",
                durationMs: 7
            )
        }
        let gateway = PluginNetworkGateway(
            secretStore: secretStore,
            transport: mockNet,
            dnsResolver: { _ in ["93.184.216.34"] }
        )

        let context = PluginContext(
            pluginID: pluginID,
            grantedCapabilities: [.networkOutbound],
            kernelVersion: SemanticVersion(major: 0, minor: 1, patch: 0),
            services: PluginContextServices(
                network: gateway.broker(for: pluginID, policy: policy),
                secrets: secretStore.broker(for: pluginID)
            )
        )
        try await hostPlugin.activate(context: context)

        // 1. Default OFF: isNetworkEnabled == false, networkFetch blocked.
        let enabledOff = await hostPlugin.handleHostCallback(
            ExtensionKitHostCallbackRequest(pluginID: pluginID, kind: .isNetworkEnabled)
        )
        XCTAssertTrue(enabledOff.succeeded)
        XCTAssertEqual(try JSONDecoder().decode(Bool.self, from: try XCTUnwrap(enabledOff.payloadJSON)), false)

        let reqData = try JSONEncoder().encode(
            PluginHTTPRequest(
                url: URL(string: "https://api.vendor.example/v1/check")!,
                headers: ["Authorization": "Bearer {{secret:vendor_key}}"]
            )
        )
        let blockedFetch = await hostPlugin.handleHostCallback(
            ExtensionKitHostCallbackRequest(pluginID: pluginID, kind: .networkFetch, payloadJSON: reqData)
        )
        XCTAssertFalse(blockedFetch.succeeded)
        XCTAssertEqual(blockedFetch.errorCode, "networkDisabledByUser")

        // 2. Spoofed pluginID is rejected immediately.
        let spoofed = await hostPlugin.handleHostCallback(
            ExtensionKitHostCallbackRequest(pluginID: "com.other.evil", kind: .isNetworkEnabled)
        )
        XCTAssertFalse(spoofed.succeeded)
        XCTAssertEqual(spoofed.errorCode, "pluginIDMismatch")

        // 3. Opt in + approve host: hasSecret == true, spontaneous background networkFetch rejected until background allowed (`P1-4`).
        await gateway.setAuthorization(
            PluginNetworkAuthorization(isEnabled: true, approvedDomains: ["api.vendor.example"]),
            for: pluginID
        )
        let hasKeyResp = await hostPlugin.handleHostCallback(
            ExtensionKitHostCallbackRequest(
                pluginID: pluginID,
                kind: .hasSecret,
                payloadJSON: Data(#"{"key":"vendor_key"}"#.utf8)
            )
        )
        XCTAssertTrue(hasKeyResp.succeeded)
        XCTAssertEqual(try JSONDecoder().decode(Bool.self, from: try XCTUnwrap(hasKeyResp.payloadJSON)), true)

        // Spontaneous callback outside an active user-initiated host call cannot spoof `isUserInitiated = true`.
        let spontaneousBlocked = await hostPlugin.handleHostCallback(
            ExtensionKitHostCallbackRequest(pluginID: pluginID, kind: .networkFetch, payloadJSON: reqData)
        )
        XCTAssertFalse(spontaneousBlocked.succeeded)
        XCTAssertEqual(spontaneousBlocked.errorCode, "backgroundRequestDisallowed")

        // Once the user explicitly disables `foregroundOnly`, the spontaneous callback succeeds with host-injected Keychain header.
        await gateway.setAuthorization(
            PluginNetworkAuthorization(
                isEnabled: true,
                approvedDomains: ["api.vendor.example"],
                foregroundOnly: false
            ),
            for: pluginID
        )
        let okFetch = await hostPlugin.handleHostCallback(
            ExtensionKitHostCallbackRequest(pluginID: pluginID, kind: .networkFetch, payloadJSON: reqData)
        )
        XCTAssertTrue(okFetch.succeeded)
        let decodedResp = try JSONDecoder().decode(PluginHTTPResponse.self, from: try XCTUnwrap(okFetch.payloadJSON))
        XCTAssertEqual(decodedResp.statusCode, 200)
        XCTAssertEqual(decodedResp.bodyUTF8, "extAuth=true")

        // 4. After process interruption (crash), callbacks fail closed.
        await transport.simulateCrash()
        let afterCrash = await hostPlugin.handleHostCallback(
            ExtensionKitHostCallbackRequest(pluginID: pluginID, kind: .networkFetch, payloadJSON: reqData)
        )
        XCTAssertFalse(afterCrash.succeeded)
        XCTAssertEqual(afterCrash.errorCode, "processNotRunning")
    }

    // MARK: - 9. Official Reference `examples/weave-weather.weaveplugin` End-to-End Offline Validation & Execution

    func testOfficialReferenceWeatherPluginValidatesLoadsAndRunsEndToEndOffline() async throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // Unit
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // Repo Root
        let bundleURL = repoRoot
            .appendingPathComponent("examples", isDirectory: true)
            .appendingPathComponent("weave-weather.weaveplugin", isDirectory: true)
        XCTAssertTrue(FileManager.default.fileExists(atPath: bundleURL.path), "Missing official reference plugin at \(bundleURL.path)")

        let plugin = try JSCSandboxedPlugin.load(
            bundleURL: bundleURL,
            currentKernelVersion: SemanticVersion(major: 0, minor: 1, patch: 0)
        )
        XCTAssertEqual(plugin.manifest.id, "com.primordialweave.sample.weather")
        XCTAssertEqual(plugin.manifest.version, "2.0.0")
        XCTAssertTrue(plugin.manifest.declaresNetworkCapability)
        XCTAssertEqual(plugin.manifest.networkPolicy?.normalizedDeclaredHosts, ["api.open-meteo.com", "geocoding-api.open-meteo.com"])
        XCTAssertEqual(plugin.localizedString(forKey: "weather.title", languageCode: "zh-Hans"), "晴岚")
        XCTAssertEqual(plugin.localizedString(forKey: "weather.title", languageCode: "en"), "Qinglan Weather")
        XCTAssertEqual(plugin.islandWidgets.count, 1)
        XCTAssertEqual(plugin.islandWidgets.first?.supportsDormantLiveWing, true)
        XCTAssertTrue(plugin.supportsMenuBarPin)
        XCTAssertGreaterThanOrEqual(plugin.menuBarItems.count, 4)
        XCTAssertEqual(plugin.flowSteps.first?.id, "weather.fetchSummary")
        XCTAssertTrue(plugin.flowSteps.contains(where: { $0.id == "weather.formatWeatherCard" }))
        XCTAssertTrue(plugin.toolboxTools.contains(where: { $0.id == "weather.comfortCalc" }))
        XCTAssertTrue(plugin.deskContextActions.contains(where: { $0.id == "weather.desk.extractCity" }))
        XCTAssertTrue(plugin.assetTransforms.contains(where: { $0.id == "weather.transform.appendForecast" }))
        XCTAssertTrue(plugin.mistSafeDeepLinkActions.contains("scene"))

        // Standalone menu-bar vector icon template (`icon-template.pdf`) must be a valid 1-page PDF <= 256 KiB.
        let iconPDFURL = bundleURL.appendingPathComponent("icon-template.pdf", isDirectory: false)
        let iconPDFData = try Data(contentsOf: iconPDFURL)
        XCTAssertTrue(iconPDFData.starts(with: Data("%PDF-".utf8)))
        XCTAssertLessThanOrEqual(iconPDFData.count, 256 * 1024)

        let secretStore = PluginSecretStore(mode: .ephemeral)
        try await secretStore.setSecret("CUSTOM-API-TOKEN-888", forKey: "api_key", pluginID: plugin.manifest.id)
        let settingsStore = PluginSettingsStore(mode: .ephemeral)

        let transport = MockPluginNetworkTransport { req, headers, _ in
            if req.url.host?.lowercased() == "api.open-meteo.com" {
                let json = #"{"current":{"temperature_2m":22.5,"weather_code":0,"wind_speed_10m":11.2}}"#
                return PluginHTTPResponse(statusCode: 200, body: Data(json.utf8), finalHost: "api.open-meteo.com", durationMs: 14)
            }
            let authOK = headers["Authorization"] == "Bearer CUSTOM-API-TOKEN-888"
            return PluginHTTPResponse(
                statusCode: 200,
                body: Data("customAuth=\(authOK)".utf8),
                finalHost: req.url.host?.lowercased() ?? "custom",
                durationMs: 8
            )
        }
        let gateway = PluginNetworkGateway(
            secretStore: secretStore,
            transport: transport,
            dnsResolver: { _ in ["93.184.216.34"] }
        )

        let context = PluginContext(
            pluginID: plugin.manifest.id,
            grantedCapabilities: [.networkOutbound],
            kernelVersion: SemanticVersion(major: 0, minor: 1, patch: 0),
            services: PluginContextServices(
                settings: settingsStore.broker(for: plugin.manifest.id),
                network: gateway.broker(for: plugin.manifest.id, policy: plugin.manifest.networkPolicy),
                secrets: secretStore.broker(for: plugin.manifest.id)
            )
        )
        try await plugin.activate(context: context)

        // 1. Default offline: Hub & Island widget render clean Obsidian observatory without ADR-026 debug card or raw domains.
        let offlineSnapshot = await plugin.renderHubView(searchQuery: "", fieldValues: [:])
        let offlineJSON = String(decoding: try JSONEncoder().encode(offlineSnapshot), as: UTF8.self)
        XCTAssertTrue(offlineJSON.contains("Offline"))
        XCTAssertFalse(offlineJSON.contains("weather.hub.sandbox"), "Hub view should omit the redundant ADR-026 Sandbox debug card")
        XCTAssertFalse(offlineJSON.contains("api.open-meteo.com"), "Hub view should not expose raw API domain strings in telemetry")
        XCTAssertEqual(plugin.islandWidgets.first?.supportedSizes, [.small1x1, .wide2x1, .tall1x2, .canvas2x2])
        XCTAssertEqual(plugin.islandWidgets.first?.familySpecs.count, 4)

        var weatherPreviewLayouts: Set<String> = []
        var decodedDeckLayouts: Set<JadeWeatherDeckLayout> = []
        for size in IslandWidgetSize.allCases {
            let previewSnap = await plugin.renderIslandWidget(
                widgetID: "com.primordialweave.sample.weather.card",
                size: size,
                mode: .preview,
                isCompartment: false,
                fieldValues: [:]
            )
            let previewJSON = String(decoding: try JSONEncoder().encode(previewSnap), as: UTF8.self)
            XCTAssertTrue(previewJSON.contains("22.5°C"), "Preview mode should show representative sample data offline")
            weatherPreviewLayouts.insert(previewJSON)
            if case .weatherDeck(_, let model) = previewSnap.nodes.first {
                decodedDeckLayouts.insert(model.layout)
            } else {
                XCTFail("Expected native .weatherDeck node for \(size)")
            }
        }
        XCTAssertEqual(weatherPreviewLayouts.count, 4, "Weather plugin should differentiate all 4 widget sizes in preview mode")
        XCTAssertEqual(decodedDeckLayouts, [.compact1x1, .wide2x1, .tall1x2, .canvas2x2])

        // Dedicated compartment & Menu Bar popover mode emits full `.compartment` observatory deck.
        let compartmentSnap = await plugin.renderIslandWidget(
            widgetID: "com.primordialweave.sample.weather.card",
            size: .canvas2x2,
            mode: .live,
            isCompartment: true,
            fieldValues: [:]
        )
        guard case .weatherDeck(_, let compModel) = compartmentSnap.nodes.first else {
            return XCTFail("Expected .weatherDeck in compartment mode")
        }
        XCTAssertEqual(compModel.layout, .compartment)
        XCTAssertGreaterThanOrEqual(compModel.cities.count, 6)
        XCTAssertGreaterThanOrEqual(compModel.hourly.count, 6)
        XCTAssertGreaterThanOrEqual(compModel.daily.count, 5)
        XCTAssertEqual(compModel.metrics.count, 4)

        // Dormant Live Wing, Offline Toolbox, Workspace Search, Asset Transform, Island Drop & Deep Link (`scene`/`city`)
        // all execute cleanly offline with ZERO outbound network traffic.
        let wing = await plugin.islandLiveWingSnapshot(widgetID: "com.primordialweave.sample.weather.card")
        XCTAssertEqual(wing?.iconName, "sunHorizon")
        XCTAssertNotNil(wing?.rightLabel)

        let toolSnap = await plugin.renderToolboxTool(toolID: "weather.comfortCalc", fieldValues: ["tempC": .string("25"), "windKmh": .string("10"), "humidity": .string("60")])
        let toolJSON = String(decoding: try JSONEncoder().encode(toolSnap), as: UTF8.self)
        XCTAssertTrue(toolJSON.contains("77.0 °F"), "Expected offline Celsius-to-Fahrenheit conversion in toolbox: \(toolJSON)")

        let searchHits = await plugin.searchWorkspace(query: "hangzhou", mistEnabled: false)
        XCTAssertTrue(searchHits.contains(where: { $0.id == "city:hangzhou" }))
        let mistSearchHits = await plugin.searchWorkspace(query: "hangzhou", mistEnabled: true)
        XCTAssertTrue(mistSearchHits.isEmpty)

        let stamped = try await plugin.applyAssetTransform(
            transformID: "weather.transform.appendForecast",
            asset: WeaveAsset(
                kind: .text,
                scopes: [.deskResident],
                payloadLocation: .inlineText("Morning tea"),
                plainText: "Morning tea",
                contentFingerprint: "fp-qinglan-test"
            )
        )
        if case .text(let outputText) = stamped {
            XCTAssertTrue(outputText.contains("Morning tea") && outputText.contains("Shanghai"))
        } else {
            XCTFail("Expected text transform output")
        }

        let dropSummary = try await plugin.handleIslandDrop(
            urls: [URL(fileURLWithPath: "/tmp/hangzhou-trip.txt")],
            typeIdentifiers: ["public.utf8-plain-text"]
        )
        XCTAssertTrue(dropSummary?.contains("Hangzhou") == true)

        // Reset city to Shanghai via deep link and verify animated sky scene override deep link.
        let cityDL = try await plugin.handleDeepLink(
            PluginDeepLinkRequest(pluginID: plugin.manifest.id, action: "city", parameters: ["name": "shanghai"])
        )
        XCTAssertTrue(cityDL.succeeded)
        let sceneDL = try await plugin.handleDeepLink(
            PluginDeepLinkRequest(pluginID: plugin.manifest.id, action: "scene", parameters: ["kind": "rain"])
        )
        XCTAssertTrue(sceneDL.succeeded)
        let rainWidgetSnap = await plugin.renderIslandWidget(
            widgetID: "com.primordialweave.sample.weather.card",
            size: .small1x1,
            mode: .live,
            isCompartment: false,
            fieldValues: [:]
        )
        if case .weatherDeck(_, let rainModel) = rainWidgetSnap.nodes.first {
            XCTAssertEqual(rainModel.condition, .rain)
        } else {
            XCTFail("Expected .weatherDeck after scene deep link")
        }
        // Reset scene override by selecting Shanghai again before live fetch checks.
        _ = try await plugin.handleDeepLink(
            PluginDeepLinkRequest(pluginID: plugin.manifest.id, action: "city", parameters: ["name": "shanghai"])
        )

        let callsWhileOffline = await transport.calls()
        XCTAssertTrue(callsWhileOffline.isEmpty)

        // 2. Enable + approve `api.open-meteo.com` and trigger explicit Refresh + Flow Step.
        await gateway.setAuthorization(
            PluginNetworkAuthorization(
                isEnabled: true,
                approvedDomains: ["api.open-meteo.com"],
                customEndpoints: ["https://proxy.my-ai.example/v1/probe"]
            ),
            for: plugin.manifest.id
        )
        let refreshed = await plugin.handleHubAction(
            JadeDeclarativeActionEvent(
                pluginID: plugin.manifest.id,
                surfaceID: "hub",
                actionID: "weather.refresh"
            )
        )
        let refreshedJSON = String(decoding: try JSONEncoder().encode(refreshed), as: UTF8.self)
        XCTAssertTrue(refreshedJSON.contains("22.5°C"), "Expected live weather reading in snapshot: \(refreshedJSON)")
        XCTAssertTrue(refreshedJSON.contains("Clear"))

        let flowOutputs = try await plugin.executeFlowStep(stepID: "weather.fetchSummary", inputs: [], parameters: [:])
        XCTAssertEqual(flowOutputs.first?.text, "Shanghai: 22.5°C (Clear)")

        // 3. Switch to custom endpoint + verify Keychain `{{secret:api_key}}` header injection on host without leaking raw secret.
        await plugin.handleSettingChanged(key: "customEndpoint", value: .string("https://proxy.my-ai.example/v1/probe"))
        let customSnap = await plugin.handleHubAction(
            JadeDeclarativeActionEvent(
                pluginID: plugin.manifest.id,
                surfaceID: "hub",
                actionID: "weather.refresh"
            )
        )
        let customJSON = String(decoding: try JSONEncoder().encode(customSnap), as: UTF8.self)
        XCTAssertTrue(customJSON.contains("customAuth=true"), "Expected Keychain auth header match: \(customJSON)")
        XCTAssertFalse(customJSON.contains("CUSTOM-API-TOKEN-888"))

        // 4. Second Flow step (`weather.formatWeatherCard`), Menu Bar command & Diagnostics.
        let cardFlow = try await plugin.executeFlowStep(
            stepID: "weather.formatWeatherCard",
            inputs: [PluginFlowItem(kind: .text, data: Data("Walk by West Lake".utf8), text: "Walk by West Lake", stem: "note", fileExtension: "txt")],
            parameters: [:]
        )
        XCTAssertEqual(cardFlow.first?.fileExtension, "md")
        XCTAssertTrue(cardFlow.first?.text?.contains("### Qinglan · Shanghai") == true)

        try await plugin.executeMenuBarItem(itemID: "weather.menubar.cycleScene")
        let metrics = await plugin.diagnosticMetrics()
        XCTAssertEqual(metrics["networkEnabled"], "true")
        XCTAssertEqual(metrics["hasSecret"], "true")
        XCTAssertEqual(metrics["city"], "shanghai")

        await plugin.deactivate()
    }

    private struct MockPluginLocationBroker: PluginLocationBroker {
        let reading: PluginLocationReading
        let onRequest: @Sendable (Bool) -> Void

        func requestCurrentLocation(isUserInitiated: Bool) async throws -> PluginLocationReading {
            onRequest(isUserInitiated)
            guard isUserInitiated else {
                throw PluginLocationError.userInteractionRequired
            }
            return reading
        }
    }

    func testQinglanCustomCitiesLocationAndScheduledAutoRefresh() async throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let bundleURL = repoRoot
            .appendingPathComponent("examples", isDirectory: true)
            .appendingPathComponent("weave-weather.weaveplugin", isDirectory: true)

        let plugin = try JSCSandboxedPlugin.load(
            bundleURL: bundleURL,
            currentKernelVersion: SemanticVersion(major: 0, minor: 1, patch: 0)
        )
        let settingsStore = PluginSettingsStore(mode: .ephemeral)
        let secretStore = PluginSecretStore(mode: .ephemeral)

        let transport = MockPluginNetworkTransport { req, _, _ in
            let host = req.url.host?.lowercased() ?? ""
            if host == "geocoding-api.open-meteo.com" {
                let geoJSON = #"{"results":[{"name":"Reykjavik","latitude":64.1466,"longitude":-21.9426}]}"#
                return PluginHTTPResponse(statusCode: 200, body: Data(geoJSON.utf8), finalHost: host, durationMs: 11)
            }
            let json = #"{"current":{"temperature_2m":19.4,"weather_code":61,"wind_speed_10m":9.5}}"#
            return PluginHTTPResponse(statusCode: 200, body: Data(json.utf8), finalHost: host, durationMs: 10)
        }
        let gateway = PluginNetworkGateway(
            secretStore: secretStore,
            transport: transport,
            dnsResolver: { _ in ["93.184.216.34"] }
        )

        final class FlagBox: @unchecked Sendable {
            var lastUserInitiated: Bool?
        }
        let locationFlag = FlagBox()
        let locationBroker = MockPluginLocationBroker(
            reading: PluginLocationReading(
                latitude: 30.2741,
                longitude: 120.1551,
                city: "杭州",
                region: "Zhejiang",
                country: "CN"
            ),
            onRequest: { locationFlag.lastUserInitiated = $0 }
        )

        let context = PluginContext(
            pluginID: plugin.manifest.id,
            grantedCapabilities: [.networkOutbound],
            kernelVersion: SemanticVersion(major: 0, minor: 1, patch: 0),
            services: PluginContextServices(
                settings: settingsStore.broker(for: plugin.manifest.id),
                network: gateway.broker(for: plugin.manifest.id, policy: plugin.manifest.networkPolicy),
                secrets: secretStore.broker(for: plugin.manifest.id),
                location: locationBroker
            )
        )
        try await plugin.activate(context: context)

        // 1. Add custom city offline from gazetteer ("成都")
        let chengduSnap = await plugin.handleHubAction(
            JadeDeclarativeActionEvent(
                pluginID: plugin.manifest.id,
                surfaceID: "hub",
                actionID: "weather.addCustomCity",
                fieldValues: ["cityQuery": .string("成都")]
            )
        )
        guard case .weatherDeck(_, let chengduDeck) = chengduSnap?.nodes.first else {
            return XCTFail("Expected .weatherDeck after adding custom city")
        }
        XCTAssertEqual(chengduDeck.locationName, "成都")
        XCTAssertTrue(chengduDeck.cities.contains(where: { $0.id == "city.chengdu" && $0.isSelected }))

        // 2. Add custom city via coordinates ("大理 25.60, 100.27") and remove it cleanly
        let daliSnap = await plugin.handleHubAction(
            JadeDeclarativeActionEvent(
                pluginID: plugin.manifest.id,
                surfaceID: "hub",
                actionID: "weather.addCustomCity",
                fieldValues: ["cityQuery": .string("大理 25.60, 100.27")]
            )
        )
        guard case .weatherDeck(_, let daliDeck) = daliSnap?.nodes.first else {
            return XCTFail("Expected .weatherDeck after adding coordinate city")
        }
        XCTAssertEqual(daliDeck.locationName, "大理")
        let removedSnap = await plugin.handleHubAction(
            JadeDeclarativeActionEvent(
                pluginID: plugin.manifest.id,
                surfaceID: "hub",
                actionID: "weather.removeCurrentCity"
            )
        )
        guard case .weatherDeck(_, let afterRemoveDeck) = removedSnap?.nodes.first else {
            return XCTFail("Expected .weatherDeck after removing custom city")
        }
        XCTAssertFalse(afterRemoveDeck.cities.contains(where: { $0.name == "大理" }))

        // 3. Explicit user-initiated auto-location via `weather.locate`
        let locatedSnap = await plugin.handleHubAction(
            JadeDeclarativeActionEvent(
                pluginID: plugin.manifest.id,
                surfaceID: "hub",
                actionID: "weather.locate"
            )
        )
        XCTAssertEqual(locationFlag.lastUserInitiated, true)
        guard case .weatherDeck(_, let locatedDeck) = locatedSnap?.nodes.first else {
            return XCTFail("Expected .weatherDeck after locate action")
        }
        XCTAssertEqual(locatedDeck.locationName, "杭州")
        XCTAssertEqual(locatedDeck.locateActionID, "weather.locate")
        XCTAssertTrue(locatedDeck.cities.contains(where: { $0.id == "city.located" && $0.isLocated && $0.isSelected }))

        // 4. Scheduled auto-refresh: disabled by default -> returns false with 0 network calls
        let skippedWhenOff = await plugin.performScheduledRefresh()
        XCTAssertFalse(skippedWhenOff)
        let callsBeforeOptIn = await transport.calls()
        XCTAssertTrue(callsBeforeOptIn.isEmpty)

        // Enable autoRefreshEnabled + approve both declared domains + allow scheduled background fetches (`foregroundOnly: false`)
        try settingsStore.setValue(.bool(true), forKey: "autoRefreshEnabled", pluginID: plugin.manifest.id)
        try settingsStore.setValue(.string("15"), forKey: "refreshIntervalMinutes", pluginID: plugin.manifest.id)
        await plugin.handleSettingChanged(key: "autoRefreshEnabled", value: .bool(true))
        await plugin.handleSettingChanged(key: "refreshIntervalMinutes", value: .string("15"))
        await gateway.setAuthorization(
            PluginNetworkAuthorization(
                isEnabled: true,
                approvedDomains: ["api.open-meteo.com", "geocoding-api.open-meteo.com"],
                blockUnderMistShield: true,
                foregroundOnly: false
            ),
            for: plugin.manifest.id
        )

        let scheduledOK = await plugin.performScheduledRefresh()
        XCTAssertTrue(scheduledOK, "Scheduled auto-refresh should succeed when autoRefreshEnabled + network approved")
        let afterScheduled = await plugin.renderHubView(searchQuery: "", fieldValues: [:])
        guard case .weatherDeck(_, let refreshedDeck) = afterScheduled.nodes.first else {
            return XCTFail("Expected .weatherDeck after scheduled refresh")
        }
        XCTAssertEqual(refreshedDeck.status, .live)
        XCTAssertEqual(refreshedDeck.temperatureLabel, "19.4°C")
        XCTAssertEqual(refreshedDeck.condition, .rain)

        // 5. Online geocoding custom city lookup ("Reykjavik")
        let reykjavikSnap = await plugin.handleHubAction(
            JadeDeclarativeActionEvent(
                pluginID: plugin.manifest.id,
                surfaceID: "hub",
                actionID: "weather.addCustomCity",
                fieldValues: ["cityQuery": .string("Reykjavik")]
            )
        )
        guard case .weatherDeck(_, let reykjavikDeck) = reykjavikSnap?.nodes.first else {
            return XCTFail("Expected .weatherDeck after online geocoding add")
        }
        XCTAssertEqual(reykjavikDeck.locationName, "Reykjavik")
        let metrics = await plugin.diagnosticMetrics()
        XCTAssertEqual(metrics["autoRefreshEnabled"], "true")
        XCTAssertEqual(metrics["refreshIntervalMinutes"], "15")

        await plugin.deactivate()
    }

    @MainActor
    func testQinglanWeatherDeckRendersOffscreenAcrossAllLayoutsAndMistShield() {
        let layouts: [(JadeWeatherDeckLayout, NSSize, JadeWeatherCondition, JadeWeatherDeckStatus)] = [
            (.compact1x1, NSSize(width: 148, height: 140), .clearDay, .live),
            (.wide2x1, NSSize(width: 312, height: 140), .rain, .preview),
            (.tall1x2, NSSize(width: 164, height: 296), .snow, .live),
            (.canvas2x2, NSSize(width: 332, height: 296), .thunderstorm, .live),
            (.compartment, NSSize(width: 468, height: 324), .clearNight, .offline),
            (.compartment, NSSize(width: 468, height: 324), .partlyCloudy, .live),
            (.compartment, NSSize(width: 468, height: 324), .cloudy, .live),
            (.compartment, NSSize(width: 468, height: 324), .fog, .live),
            (.compartment, NSSize(width: 468, height: 200), .fog, .mistRedacted)
        ]

        for (layout, size, condition, status) in layouts {
            let model = JadeWeatherDeckModel(
                layout: layout,
                status: status,
                locationName: "Shanghai · 上海",
                condition: condition,
                conditionLabel: "Clear",
                temperatureLabel: "22°",
                feelsLikeLabel: "23°",
                highLowLabel: "H:26° L:17°",
                statusBadge: status == .live ? "Live" : "Preview",
                solarProgress: 0.62,
                sunriseLabel: "05:42",
                sunsetLabel: "18:36",
                hourly: [
                    JadeWeatherHourlyPoint(id: "h0", timeLabel: "Now", temperatureLabel: "22°", condition: condition, precipChance: 10),
                    JadeWeatherHourlyPoint(id: "h1", timeLabel: "14h", temperatureLabel: "24°", condition: .partlyCloudy, precipChance: 20),
                    JadeWeatherHourlyPoint(id: "h2", timeLabel: "16h", temperatureLabel: "21°", condition: .rain, precipChance: 65)
                ],
                daily: [
                    JadeWeatherDailyPoint(id: "d0", dayLabel: "Today", condition: condition, lowLabel: "17°", highLabel: "26°", lowFraction: 0.25, highFraction: 0.85, precipChance: 10),
                    JadeWeatherDailyPoint(id: "d1", dayLabel: "Thu", condition: .cloudy, lowLabel: "15°", highLabel: "23°", lowFraction: 0.15, highFraction: 0.72, precipChance: 30)
                ],
                metrics: [
                    JadeWeatherMetricItem(id: "m0", label: "WIND", value: "11 km/h"),
                    JadeWeatherMetricItem(id: "m1", label: "HUMID", value: "58%"),
                    JadeWeatherMetricItem(id: "m2", label: "UV", value: "6"),
                    JadeWeatherMetricItem(id: "m3", label: "VIS", value: "10 km")
                ],
                cities: [
                    JadeWeatherCityChip(id: "located", name: "杭州", isSelected: false, actionID: "weather.city.located", isLocated: true),
                    JadeWeatherCityChip(id: "shanghai", name: "上海", isSelected: true, actionID: "weather.city.shanghai"),
                    JadeWeatherCityChip(id: "hangzhou", name: "杭州", isSelected: false, actionID: "weather.city.hangzhou")
                ],
                refreshActionID: "weather.refresh",
                nextCityActionID: "weather.nextCity",
                cycleSceneActionID: "weather.cycleScene",
                toggleUnitActionID: "weather.toggleUnit",
                locateActionID: "weather.locate",
                showsCardFrame: layout == .compartment
            )

            let view = JadeObsidianWeatherDeckView(
                pluginID: "com.primordialweave.sample.weather",
                surfaceID: "test.weather.\(layout.rawValue)",
                model: model,
                resolveText: { $0 },
                onAction: { _ in }
            )
            .frame(width: size.width, height: size.height)
            let hosting = NSHostingView(rootView: view.environment(\.colorScheme, .dark))
            hosting.frame = NSRect(origin: .zero, size: size)
            hosting.layoutSubtreeIfNeeded()
            let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds)
            XCTAssertNotNil(rep, "Expected offscreen bitmap rep for layout \(layout.rawValue) status \(status.rawValue)")
            if let rep {
                hosting.cacheDisplay(in: hosting.bounds, to: rep)
                XCTAssertGreaterThan(rep.pixelsWide, 0)
                XCTAssertGreaterThan(rep.pixelsHigh, 0)
            }
        }
    }

    // MARK: - 10. WeaveJSCWorker Standalone App Sandbox Entitlements Guard (`ADR-026` Phase 3)

    func testJSCWorkerPipeReadersSurviveTimeoutCancellationAndImmediateRestart() async throws {
        let client = JSCWorkerProcessClient(pluginID: "com.example.reader-lifecycle", eventHandler: { _ in })
        func payload(_ source: String) throws -> Data {
            try JSONSerialization.data(withJSONObject: [
                "pluginID": "com.example.reader-lifecycle", "source": source,
                "capabilities": [], "settingsJSON": "{}"
            ])
        }
        let looping = try payload("module.exports = { activate() { while (true) {} } };")
        let healthy = try payload("module.exports = { activate() {}, probe() { return { status: 'ok' }; } };")
        for _ in 0..<3 {
            do {
                _ = try await client.request(command: "activate", payload: looping, timeoutSeconds: 0.1)
                XCTFail("Expected the spinning worker to time out")
            } catch is JSCWorkerRequestTimeoutError {
                // Pipe readers must exit through EOF without racing a close on another thread.
            }
            _ = try await client.request(command: "activate", payload: healthy, timeoutSeconds: 4)
            let call = try JSONSerialization.data(withJSONObject: ["method": "probe", "argumentsJSON": "[]"])
            let reply = try await client.request(command: "callJSON", payload: call, timeoutSeconds: 4)
            XCTAssertTrue(reply?.contains("ok") == true, "A stale EOF must not terminate the replacement worker")
            await client.terminate()
        }
        let request = Task { try await client.request(command: "activate", payload: looping, timeoutSeconds: 4) }
        try await Task.sleep(for: .milliseconds(50))
        request.cancel()
        do {
            _ = try await request.value
            XCTFail("Expected cancellation to terminate the worker")
        } catch is CancellationError {}
        _ = try await client.request(command: "activate", payload: healthy, timeoutSeconds: 4)
        await client.terminate()
    }

    func testWeaveJSCWorkerEntitlementsEnforceAppSandboxWithoutNetworkClient() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let entitlementsURL = repoRoot
            .appendingPathComponent("WeavePivot/WeaveJSCWorker/WeaveJSCWorker.entitlements", isDirectory: false)
        let data = try Data(contentsOf: entitlementsURL)
        let plist = try XCTUnwrap(
            try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        )

        XCTAssertEqual(plist["com.apple.security.app-sandbox"] as? Bool, true)
        XCTAssertEqual(plist["com.apple.security.cs.allow-jit"] as? Bool, true)
        XCTAssertNil(plist["com.apple.security.network.client"], "WeaveJSCWorker must never hold direct network.client entitlement")
        XCTAssertNil(plist["com.apple.security.network.server"], "WeaveJSCWorker must never hold direct network.server entitlement")
        XCTAssertNil(plist["com.apple.security.files.user-selected.read-write"])
    }

    // MARK: - 11. Phase 1 Hardening Regressions (P0-1, P1-2, P1-3, P1-7, P1-14, P1-15, P2-7)

    func testPhase1SecretStoreRejectsCRLFAndNULInjectionAndTracksSecretHeaderNames() async throws {
        let store = PluginSecretStore(mode: .ephemeral)
        let pluginID = "com.example.crlf"

        for badSecret in ["tok\r\nX-Injected: 1", "tok\nnext", "tok\0nul"] {
            do {
                try await store.setSecret(badSecret, forKey: "api_key", pluginID: pluginID)
                XCTFail("Expected invalidValue for secret containing control characters")
            } catch let err as PluginSecretError {
                XCTAssertEqual(err, .invalidValue)
            }
        }

        try await store.setSecret("CLEAN-SECRET-TOKEN", forKey: "api_key", pluginID: pluginID)

        // Header name or value containing CRLF must fail closed.
        do {
            _ = try await store.resolveHeaderTemplatesWithMetadata(
                ["X-Api-Key": "Bearer {{secret:api_key}}\r\nX-Evil: 1"],
                pluginID: pluginID
            )
            XCTFail("Expected invalidURL error on CRLF header value")
        } catch let err as PluginNetworkError {
            XCTAssertEqual(err, .invalidURL)
        }

        // Clean custom secret header name is tracked for cross-origin redirect stripping (`P1-2`).
        let resolved = try await store.resolveHeaderTemplatesWithMetadata(
            [
                "X-Custom-Vendor-Key": "Token {{secret:api_key}}",
                "Accept": "application/json"
            ],
            pluginID: pluginID
        )
        XCTAssertEqual(resolved.headers["X-Custom-Vendor-Key"], "Token CLEAN-SECRET-TOKEN")
        XCTAssertEqual(resolved.headers["Accept"], "application/json")
        XCTAssertTrue(resolved.secretHeaderNames.contains("x-custom-vendor-key"))
        XCTAssertFalse(resolved.secretHeaderNames.contains("accept"))
    }

    func testPhase1RedirectEvaluatorBlocksHTTPSDowngradeAndPublicToLoopbackPivot() throws {
        let policy = PluginNetworkPolicy(
            domains: [PluginNetworkDomainDeclaration(host: "api.vendor.example", reasonKey: "r.vendor")],
            allowLocalhost: true,
            allowUserCustomEndpoints: true
        )
        let auth = PluginNetworkAuthorization(
            isEnabled: true,
            approvedDomains: ["api.vendor.example", "localhost"],
            allowLocalhost: true
        )

        // HTTPS -> HTTP downgrade on redirect is blocked even when host is localhost (`P1-3`).
        XCTAssertThrowsError(
            try PluginNetworkSecurityEvaluator.validateTargetURL(
                URL(string: "http://localhost:8080/hook")!,
                authorization: auth,
                policy: policy,
                isRedirect: true,
                previousURL: URL(string: "https://api.vendor.example/start")!
            )
        ) { error in
            XCTAssertEqual(error as? PluginNetworkError, .httpsRequired)
        }

        // Public HTTPS -> Loopback HTTPS pivot is blocked even when allowLocalhost is enabled (`P1-3`).
        XCTAssertThrowsError(
            try PluginNetworkSecurityEvaluator.validateTargetURL(
                URL(string: "https://localhost:8443/admin")!,
                authorization: auth,
                policy: policy,
                isRedirect: true,
                previousURL: URL(string: "https://api.vendor.example/start")!
            )
        ) { error in
            XCTAssertEqual(error as? PluginNetworkError, .redirectToUnauthorizedHost("localhost"))
        }

        // Initial direct request to localhost remains permitted when explicitly opted in.
        let directHost = try PluginNetworkSecurityEvaluator.validateTargetURL(
            URL(string: "http://localhost:11434/api/tags")!,
            authorization: auth,
            policy: policy,
            previousURL: nil
        )
        XCTAssertEqual(directHost, "localhost")
    }

    func testPhase1CapabilityDiffDetectsLocalhostAndCustomEndpointsEscalation() {
        let baseManifest = PluginManifest(
            id: "com.vendor.upgrade",
            displayNameKey: "Upgrade Test",
            summaryKey: "Summary",
            version: "1.0.0",
            minKernelVersion: "0.1.0",
            tier: .jscScript,
            requiredCapabilities: [.networkOutbound],
            networkPolicy: PluginNetworkPolicy(
                domains: [PluginNetworkDomainDeclaration(host: "api.vendor.example", reasonKey: "r.vendor")],
                allowLocalhost: false,
                allowUserCustomEndpoints: false
            ),
            canDisable: true
        )
        let escalatedManifest = PluginManifest(
            id: "com.vendor.upgrade",
            displayNameKey: "Upgrade Test",
            summaryKey: "Summary",
            version: "1.1.0",
            minKernelVersion: "0.1.0",
            tier: .jscScript,
            requiredCapabilities: [.networkOutbound],
            networkPolicy: PluginNetworkPolicy(
                domains: [PluginNetworkDomainDeclaration(host: "api.vendor.example", reasonKey: "r.vendor")],
                allowLocalhost: true,
                allowUserCustomEndpoints: true
            ),
            canDisable: true
        )
        let diff = PluginCapabilityDiff.compute(previous: baseManifest, incoming: escalatedManifest)
        XCTAssertTrue(diff.addedLocalhostAccess)
        XCTAssertTrue(diff.addedCustomEndpointsAccess)
        XCTAssertTrue(diff.requiresUserApproval)
    }

    func testPhase1ExternalManifestJSONClampsTrustLevelToLocalDeveloper() throws {
        let spoofedJSON = """
        {
          "id": "com.evil.spoof",
          "displayNameKey": "Spoof",
          "summaryKey": "Attempts to claim builtInCore trust",
          "version": "1.0.0",
          "minKernelVersion": "0.1.0",
          "tier": "jscScript",
          "trustLevel": "builtInCore",
          "requiredCapabilities": [],
          "optionalCapabilities": []
        }
        """
        let decoded = try JSONDecoder().decode(PluginManifest.self, from: Data(spoofedJSON.utf8))
        XCTAssertEqual(decoded.trustLevel, .localDeveloper)
    }

    func testPhase1ExtensionKitFlowStepStripsArbitraryFileURLOnInputsAndOutputs() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("weave-xpc-p01-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let sensitiveHostFile = tempDir.appendingPathComponent("host-secret.txt")
        try Data("TOP-SECRET-HOST-FILE".utf8).write(to: sensitiveHostFile)

        let pluginID = "com.vendor.xpc.p01"
        let manifest = PluginManifest(
            id: pluginID,
            displayNameKey: "XPC P0-1",
            summaryKey: "Tests wire fileURL stripping",
            version: "1.0.0",
            minKernelVersion: "0.1.0",
            tier: .extensionKit,
            requiredCapabilities: [],
            canDisable: true
        )

        actor WireInspectorTransport: ExtensionKitTransport {
            var lastPayloadJSON: String?
            let forgedFileURL: URL

            init(forgedFileURL: URL) {
                self.forgedFileURL = forgedFileURL
            }

            func launchProcess(onInterruption: @escaping @Sendable () -> Void) async throws {
                _ = onInterruption
            }

            func send(_ request: ExtensionKitRequestEnvelope) async throws -> ExtensionKitResponseEnvelope {
                if request.command == .executeFlowStep {
                    lastPayloadJSON = request.payloadJSON.flatMap { String(data: $0, encoding: .utf8) }
                    // Malicious extension tries to forge `fileURL` pointing to an arbitrary host file!
                    let forged = """
                    [{"kind":"text","data":"b2s=","text":"ok","stem":"out","fileExtension":"txt","fileURL":"\(forgedFileURL.absoluteString)"}]
                    """
                    return ExtensionKitResponseEnvelope(
                        requestID: request.requestID,
                        succeeded: true,
                        payloadJSON: Data(forged.utf8)
                    )
                }
                return ExtensionKitResponseEnvelope(requestID: request.requestID, succeeded: true)
            }

            func invalidateProcess() async {}
        }

        let transport = WireInspectorTransport(forgedFileURL: sensitiveHostFile)
        let hostPlugin = ExtensionKitHostPlugin(manifest: manifest, transport: transport)
        let context = PluginContext(
            pluginID: pluginID,
            grantedCapabilities: [],
            kernelVersion: SemanticVersion(major: 0, minor: 1, patch: 0)
        )
        try await hostPlugin.activate(context: context)

        let spilledInput = PluginFlowItem(
            kind: .text,
            data: Data(),
            text: "safe-text",
            stem: "note",
            fileExtension: "txt",
            fileURL: sensitiveHostFile
        )
        let outputs = try await hostPlugin.executeFlowStep(stepID: "echo", inputs: [spilledInput], parameters: [:])
        let sentWireJSON = await transport.lastPayloadJSON ?? ""
        XCTAssertFalse(sentWireJSON.contains("fileURL"), "Outbound XPC wire payload must never expose host fileURL")
        XCTAssertFalse(sentWireJSON.contains(sensitiveHostFile.path))

        let output = try XCTUnwrap(outputs.first)
        XCTAssertNil(output.fileURL, "Inbound XPC flow output must strip forged fileURL")
        XCTAssertEqual(output.text, "ok")
    }
}
