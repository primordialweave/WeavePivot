import AppKit
import Foundation
import SwiftUI
import XCTest
@testable import WeavePluginKit
@testable import WeaveKernelCore
@testable import WeaveServices
@testable import WeaveDesignSystem

// MARK: - Deterministic Offline Mock Transport (`ADR-026`, zero real sockets)

actor MockPluginNetworkTransport: PluginNetworkTransport {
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

final class MutableTestClock: @unchecked Sendable {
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
}
