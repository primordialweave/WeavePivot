import CryptoKit
import Foundation
import os
import XCTest
@testable import WeavePluginKit
@testable import WeaveKernelCore
@testable import WeaveServices

// MARK: - Live Anonymous `NSXPCListener` Remote Extension Server (Real macOS XPC Loopback, Zero Network)

private final class LoopbackXPCExtensionService: NSObject, WeaveExtensionRemoteXPCProtocol, @unchecked Sendable {
    weak var connection: NSXPCConnection?

    func performRequest(_ envelopeData: Data, reply: @escaping (Data?, String?) -> Void) {
        guard let request = try? JSONDecoder().decode(ExtensionKitRequestEnvelope.self, from: envelopeData) else {
            reply(nil, "decode_request_failed")
            return
        }

        switch request.command {
        case .activate, .deactivate:
            let resp = ExtensionKitResponseEnvelope(requestID: request.requestID, succeeded: true)
            reply(try? JSONEncoder().encode(resp), nil)

        case .renderHubView:
            let snapshot = JadeDeclarativeViewSnapshot(
                title: "XPC Remote Hub",
                subtitle: "Bidirectional NSXPCConnection",
                iconName: "globe",
                nodes: [.text(id: "xpc.ok", content: "Live XPC OK", style: .body)]
            )
            let resp = ExtensionKitResponseEnvelope(
                requestID: request.requestID,
                succeeded: true,
                payloadJSON: try? JSONEncoder().encode(snapshot)
            )
            reply(try? JSONEncoder().encode(resp), nil)

        case .executeCommand:
            // Exercise REAL reverse host callback over the SAME live NSXPCConnection!
            guard let hostProxy = connection?.remoteObjectProxyWithErrorHandler({ err in
                reply(nil, "reverse_xpc_error: \(err.localizedDescription)")
            }) as? any WeaveExtensionHostCallbackXPCProtocol else {
                reply(nil, "missing_host_callback_proxy")
                return
            }

            let httpRequest = PluginHTTPRequest(
                url: URL(string: "https://api.xpc-vendor.example/v1/echo?secretQuery=DO_NOT_LOG")!,
                method: .post,
                headers: ["Authorization": "Bearer {{secret:xpc_token}}"],
                body: Data("ping-over-xpc".utf8),
                isUserInitiated: true
            )
            guard let httpData = try? JSONEncoder().encode(httpRequest),
                  let cbData = try? JSONEncoder().encode(
                    ExtensionKitHostCallbackRequest(
                        pluginID: request.pluginID,
                        kind: .networkFetch,
                        payloadJSON: httpData
                    )
                  ) else {
                reply(nil, "encode_callback_failed")
                return
            }

            hostProxy.performHostCallback(cbData) { cbRespData, cbError in
                if let cbError {
                    let resp = ExtensionKitResponseEnvelope(
                        requestID: request.requestID,
                        succeeded: false,
                        errorMessage: cbError
                    )
                    reply(try? JSONEncoder().encode(resp), nil)
                    return
                }
                guard let cbRespData,
                      let cbResp = try? JSONDecoder().decode(ExtensionKitHostCallbackResponse.self, from: cbRespData) else {
                    reply(nil, "decode_callback_response_failed")
                    return
                }
                let resp = ExtensionKitResponseEnvelope(
                    requestID: request.requestID,
                    succeeded: cbResp.succeeded,
                    payloadJSON: cbResp.payloadJSON,
                    errorMessage: cbResp.errorCode ?? cbResp.errorMessage
                )
                reply(try? JSONEncoder().encode(resp), nil)
            }

        default:
            let resp = ExtensionKitResponseEnvelope(requestID: request.requestID, succeeded: true)
            reply(try? JSONEncoder().encode(resp), nil)
        }
    }
}

private final class LoopbackXPCListenerDelegate: NSObject, NSXPCListenerDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var connections: [NSXPCConnection] = []

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection newConnection: NSXPCConnection) -> Bool {
        _ = listener
        let service = LoopbackXPCExtensionService()
        service.connection = newConnection
        newConnection.exportedInterface = NSXPCInterface(with: WeaveExtensionRemoteXPCProtocol.self)
        newConnection.exportedObject = service
        newConnection.remoteObjectInterface = NSXPCInterface(with: WeaveExtensionHostCallbackXPCProtocol.self)
        newConnection.resume()
        lock.withLock { connections.append(newConnection) }
        return true
    }

    func simulateRemoteCrash() {
        let active = lock.withLock { () -> [NSXPCConnection] in
            let copy = connections
            connections.removeAll()
            return copy
        }
        for conn in active {
            conn.invalidate()
        }
    }
}

private actor OfflineEchoNetworkTransport: PluginNetworkTransport {
    func execute(
        _ request: PluginHTTPRequest,
        resolvedHeaders: [String: String],
        maxResponseBytes: Int,
        validateRedirect: @escaping RedirectValidator
    ) async throws -> PluginHTTPResponse {
        _ = maxResponseBytes
        _ = validateRedirect
        let authMatched = resolvedHeaders["Authorization"] == "Bearer XPC-KEYCHAIN-SECRET-42"
        return PluginHTTPResponse(
            statusCode: 200,
            headers: ["Content-Type": "text/plain"],
            body: Data("xpcEchoOK=\(authMatched)".utf8),
            finalHost: request.url.host?.lowercased() ?? "api.xpc-vendor.example",
            durationMs: 6
        )
    }
}

final class PluginXPCAndSignedCatalogTests: XCTestCase {

    // MARK: - 1. Live Bidirectional `NSXPCConnection` + Reverse Host Network Callback + Crash Isolation

    func testLiveBidirectionalNSXPCConnectionRoutesRequestsReverseNetworkFetchAndHandlesCrash() async throws {
        let listener = NSXPCListener.anonymous()
        let listenerDelegate = LoopbackXPCListenerDelegate()
        listener.delegate = listenerDelegate
        listener.resume()
        defer { listener.invalidate() }

        let pluginID = "com.vendor.livexpc"
        let policy = PluginNetworkPolicy(
            domains: [PluginNetworkDomainDeclaration(host: "api.xpc-vendor.example", reasonKey: "r.xpc")]
        )
        let manifest = PluginManifest(
            id: pluginID,
            displayNameKey: "livexpc.title",
            version: "1.0.0",
            minKernelVersion: "0.1.0",
            tier: .extensionKit,
            requiredCapabilities: [.networkOutbound],
            networkPolicy: policy,
            canDisable: true
        )

        let transport = LiveExtensionKitProcessTransport(
            bundleIdentifier: "\(pluginID).extension",
            endpoint: listener.endpoint,
            requestTimeoutSeconds: 8
        )
        let interruptionFired = expectation(description: "Unexpected XPC invalidation notifies host")
        let hostPlugin = ExtensionKitHostPlugin(
            manifest: manifest,
            contributions: ExternalPluginContributionsManifest(
                quickCommands: [QuickCommandDescriptor(id: "cmd.xpcfetch", titleKey: "cmd.title", iconSystemName: "globe")]
            ),
            transport: transport,
            onProcessInterrupted: { _ in
                interruptionFired.fulfill()
            }
        )

        let secretStore = PluginSecretStore(mode: .ephemeral)
        try await secretStore.setSecret("XPC-KEYCHAIN-SECRET-42", forKey: "xpc_token", pluginID: pluginID)
        let gateway = PluginNetworkGateway(
            secretStore: secretStore,
            transport: OfflineEchoNetworkTransport(),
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
        XCTAssertEqual(hostPlugin.processState, .running)

        // Forward XPC call: renderHubView returns remote declarative snapshot over real NSXPCConnection.
        let hubSnapshot = await hostPlugin.renderHubView(searchQuery: "", fieldValues: [:])
        XCTAssertEqual(hubSnapshot.title, "XPC Remote Hub")

        // Reverse XPC callback while network is still default-OFF MUST fail with `networkDisabledByUser`.
        do {
            try await hostPlugin.executeQuickCommand(commandID: "cmd.xpcfetch")
            XCTFail("Expected remote command to fail while plugin network is default OFF")
        } catch let err as ExtensionKitHostError {
            XCTAssertEqual(err, .remoteError("networkDisabledByUser"))
        }

        // Enable network + approve host -> reverse XPC callback invokes PluginNetworkGateway with host-side Keychain injection!
        await gateway.setAuthorization(
            PluginNetworkAuthorization(isEnabled: true, approvedDomains: ["api.xpc-vendor.example"]),
            for: pluginID
        )
        try await hostPlugin.executeQuickCommand(commandID: "cmd.xpcfetch")

        // Verify redacted audit recorded host-only without query string or secret!
        let audits = await gateway.auditEntries(for: pluginID)
        XCTAssertEqual(audits.first?.outcome, .allowed)
        XCTAssertEqual(audits.first?.host, "api.xpc-vendor.example")
        XCTAssertEqual(audits.first?.statusCode, 200)
        let auditJSON = String(decoding: try JSONEncoder().encode(audits), as: UTF8.self)
        XCTAssertFalse(auditJSON.contains("DO_NOT_LOG"))
        XCTAssertFalse(auditJSON.contains("XPC-KEYCHAIN-SECRET-42"))

        // Simulate remote `.appex` crash by invalidating server-side XPC connection.
        listenerDelegate.simulateRemoteCrash()
        await fulfillment(of: [interruptionFired], timeout: 3.0)
        XCTAssertEqual(hostPlugin.processState, .interrupted)
        XCTAssertEqual(hostPlugin.interruptionCount, 1)

        do {
            try await hostPlugin.executeQuickCommand(commandID: "cmd.xpcfetch")
            XCTFail("Expected processInterrupted after remote XPC crash")
        } catch let err as ExtensionKitHostError {
            XCTAssertEqual(err, .processInterrupted(pluginID: pluginID))
        }
    }

    // MARK: - 2. Canonical Recursive Bundle SHA-256 Digest Cross-Verified Against Python CLI & Symlink Rejection

    func testBundleDigestMatchesPythonCLIAndRejectsSymlinks() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let weatherBundle = repoRoot.appendingPathComponent("examples/weave-weather.weaveplugin", isDirectory: true)
        let cliScript = repoRoot.appendingPathComponent("scripts/weave-plugin.py", isDirectory: false)

        let swiftDigest = try PluginBundleDigest.computeSHA256(bundleURL: weatherBundle)
        XCTAssertEqual(swiftDigest.count, 64)

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        proc.arguments = [cliScript.path, "hash", weatherBundle.path]
        let outPipe = Pipe()
        proc.standardOutput = outPipe
        try proc.run()
        proc.waitUntilExit()
        XCTAssertEqual(proc.terminationStatus, 0)
        let pyDigest = String(decoding: outPipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        XCTAssertEqual(swiftDigest, pyDigest, "Swift PluginBundleDigest and weave-plugin.py hash must match byte-for-byte")

        // Symlink inside bundle MUST be rejected.
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("weavepivot-digest-sym-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        try FileManager.default.createSymbolicLink(atPath: tempDir.appendingPathComponent("evil").path, withDestinationPath: "/etc/hosts")
        XCTAssertThrowsError(try PluginBundleDigest.computeSHA256(bundleURL: tempDir)) { err in
            XCTAssertEqual(err as? PluginCatalogError, .symlinkRejected("evil"))
        }
    }

    // MARK: - 3. Ed25519 Signed Catalog Verification, Tamper Rejection & ExternalPluginManager SHA-256 Hard-Block

    func testSignedCatalogVerificationPersistenceAndTamperedBundleBlock() async throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("weavepivot-catalog-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let bundleURL = tempRoot.appendingPathComponent("verified.weaveplugin", isDirectory: true)
        try FileManager.default.createDirectory(at: bundleURL, withIntermediateDirectories: true)
        let pluginID = "com.dev.verified"
        let manifest = PluginManifest(
            id: pluginID,
            displayNameKey: "verified.title",
            version: "1.0.0",
            minKernelVersion: "0.1.0",
            tier: .jscScript,
            requiredCapabilities: [.localProcessStatus],
            canDisable: true
        )
        try JSONEncoder().encode(manifest).write(to: bundleURL.appendingPathComponent("manifest.json"))
        try "module.exports = { activate() {}, deactivate() {} };".data(using: .utf8)!
            .write(to: bundleURL.appendingPathComponent("index.js"))

        let cleanDigest = try PluginBundleDigest.computeSHA256(bundleURL: bundleURL)
        let privateKey = Curve25519.Signing.PrivateKey()
        let trustedKey = PluginCatalogTrustedKey(
            id: "primordialweave-test-2026",
            label: "Official Test Key",
            publicKeyBase64: privateKey.publicKey.rawRepresentation.base64EncodedString()
        )
        let payload = PluginCatalogPayload(
            catalogID: "official.test",
            title: "WeavePivot Test Catalog",
            generatedAt: Date(timeIntervalSince1970: 1_764_800_000),
            entries: [
                PluginCatalogEntry(
                    pluginID: pluginID,
                    displayName: "Verified Plugin",
                    summary: "Signed reference bundle",
                    author: "Primordial Weave",
                    version: "1.0.0",
                    tier: .jscScript,
                    requiredCapabilities: [.localProcessStatus],
                    bundleSHA256: cleanDigest,
                    trustTier: .officialCurated
                )
            ]
        )
        let signedDoc = try PluginCatalogVerifier.sign(
            payload: payload,
            signingKeyID: trustedKey.id,
            privateKey: privateKey
        )
        let signedData = try JSONEncoder().encode(signedDoc)

        // 1. Untrusted key is rejected.
        let catalogDir = tempRoot.appendingPathComponent("catalogs", isDirectory: true)
        let store = PluginCatalogStore(mode: .persistent(directoryURL: catalogDir))
        do {
            _ = try await store.importSignedCatalog(data: signedData)
            XCTFail("Expected untrustedSigningKey")
        } catch let err as PluginCatalogError {
            XCTAssertEqual(err, .untrustedSigningKey(trustedKey.id))
        }

        // 2. Add trusted key, verify 1-byte tampered payload fails `.invalidSignature`.
        try await store.addTrustedKey(trustedKey)
        let tamperedDoc = SignedPluginCatalogDocument(
            payloadJSON: signedDoc.payloadJSON.replacingOccurrences(of: "Verified Plugin", with: "Evil Plugin"),
            signingKeyID: signedDoc.signingKeyID,
            signatureBase64: signedDoc.signatureBase64
        )
        do {
            _ = try await store.importSignedCatalog(data: try JSONEncoder().encode(tamperedDoc))
            XCTFail("Expected invalidSignature for tampered catalog")
        } catch let err as PluginCatalogError {
            XCTAssertEqual(err, .invalidSignature)
        }

        // 3. Valid signature imports cleanly and survives persistent cold reload.
        let imported = try await store.importSignedCatalog(data: signedData)
        XCTAssertEqual(imported.id, "official.test")
        XCTAssertEqual(imported.entries.count, 1)

        let reloadedStore = PluginCatalogStore(mode: .persistent(directoryURL: catalogDir))
        await reloadedStore.loadPersisted()
        let reloadedCatalogs = await reloadedStore.verifiedCatalogs()
        XCTAssertEqual(reloadedCatalogs.count, 1)
        XCTAssertEqual(reloadedCatalogs.first?.id, "official.test")

        // 4. ExternalPluginManager verifies clean bundle SHA-256 and permits installation.
        let registry = PluginRegistry()
        let manager = ExternalPluginManager(
            mode: .ephemeral,
            registry: registry,
            settingsStore: PluginSettingsStore(mode: .ephemeral),
            dataStore: PluginDataStore(mode: .ephemeral),
            catalogStore: reloadedStore
        )
        let cleanReview = await manager.reviewBundle(at: bundleURL)
        XCTAssertTrue(cleanReview.canInstall)
        if case .verifiedMatch(let matchedEntry, let catalogID, let digest) = cleanReview.catalogMatch {
            XCTAssertEqual(matchedEntry.pluginID, pluginID)
            XCTAssertEqual(catalogID, "official.test")
            XCTAssertEqual(digest, cleanDigest)
        } else {
            XCTFail("Expected verifiedMatch, got \(String(describing: cleanReview.catalogMatch))")
        }

        // 5. Tamper 1 byte in `index.js`: review marks `.digestMismatch` and `installBundle` HARD BLOCKS!
        try "module.exports = { activate() { /* TAMPERED */ }, deactivate() {} };".data(using: .utf8)!
            .write(to: bundleURL.appendingPathComponent("index.js"))
        let tamperedReview = await manager.reviewBundle(at: bundleURL)
        XCTAssertFalse(tamperedReview.canInstall)
        XCTAssertTrue(tamperedReview.catalogMatch?.isDigestMismatch == true)

        do {
            _ = try await manager.installBundle(at: bundleURL, approvedCapabilities: true, activateImmediately: false)
            XCTFail("Expected catalogIntegrityMismatch when installing tampered bundle")
        } catch let err as ExternalPluginInstallError {
            if case .catalogIntegrityMismatch(let expected, let actual) = err {
                XCTAssertEqual(expected, cleanDigest)
                XCTAssertNotEqual(actual, cleanDigest)
            } else {
                XCTFail("Unexpected install error: \(err)")
            }
        }
    }

    // MARK: - 4. Cross-Tool OpenSSL CLI (`scripts/weave-plugin.py`) -> Swift `CryptoKit` Verification

    func testPythonCLISignedCatalogVerifiesDirectlyInSwiftCryptoKitStore() async throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let weatherBundle = repoRoot.appendingPathComponent("examples/weave-weather.weaveplugin", isDirectory: true)
        let cliScript = repoRoot.appendingPathComponent("scripts/weave-plugin.py", isDirectory: false)

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("weavepivot-cli-interop-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        func runCLI(_ args: [String]) throws {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
            p.arguments = [cliScript.path] + args
            try p.run()
            p.waitUntilExit()
            XCTAssertEqual(p.terminationStatus, 0, "CLI failed for args: \(args)")
        }

        let keysDir = tempDir.appendingPathComponent("keys", isDirectory: true)
        let catalogOut = tempDir.appendingPathComponent("weather-catalog.json", isDirectory: false)
        try runCLI(["keygen", "--out-dir", keysDir.path, "--key-id", "cli-interop-2026", "--label", "CLI Interop"])
        try runCLI([
            "catalog-sign",
            "--catalog-id", "official.weather.cli",
            "--title", "CLI Signed Weather Catalog",
            "--key-id", "cli-interop-2026",
            "--private-key", keysDir.appendingPathComponent("cli-interop-2026.private.pem").path,
            "--trust-tier", "officialCurated",
            "--bundles", weatherBundle.path,
            "-o", catalogOut.path
        ])

        let trustedKeyData = try Data(contentsOf: keysDir.appendingPathComponent("cli-interop-2026.trusted-key.json"))
        let trustedKey = try JSONDecoder().decode(PluginCatalogTrustedKey.self, from: trustedKeyData)
        let catalogData = try Data(contentsOf: catalogOut)

        let store = PluginCatalogStore(mode: .ephemeral)
        try await store.addTrustedKey(trustedKey)
        let verified = try await store.importSignedCatalog(data: catalogData)
        XCTAssertEqual(verified.id, "official.weather.cli")
        XCTAssertEqual(verified.entries.first?.pluginID, "com.primordialweave.sample.weather")

        let match = try await store.matchBundle(
            at: weatherBundle,
            pluginID: "com.primordialweave.sample.weather",
            version: "2.0.0"
        )
        if case .verifiedMatch(let entry, let catalogID, _) = match {
            XCTAssertEqual(entry.pluginID, "com.primordialweave.sample.weather")
            XCTAssertEqual(catalogID, "official.weather.cli")
        } else {
            XCTFail("Expected CLI-signed catalog to match real examples/weave-weather.weaveplugin, got \(match)")
        }
    }

    func testPluginPackageValidatorRejectsNestedSymlinkAndSymlinkedContributionsJSON() throws {
        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("weave-symlink-pkg-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempRoot) }

        let outsideSecret = tempRoot.appendingPathComponent("outside.txt")
        try Data("outside-secret".utf8).write(to: outsideSecret)

        let manifestJSON = """
        {
          "id": "com.test.symlink.audit",
          "displayNameKey": "test.symlink",
          "version": "1.0.0",
          "minKernelVersion": "0.1.0",
          "tier": "declarativeJS",
          "requiredCapabilities": [],
          "optionalCapabilities": [],
          "entrypoint": "index.js"
        }
        """

        // 1. Nested symlink inside a subdirectory must be rejected recursively.
        let nestedBundle = tempRoot.appendingPathComponent("nested.weaveplugin", isDirectory: true)
        let subDir = nestedBundle.appendingPathComponent("subdir", isDirectory: true)
        try fm.createDirectory(at: subDir, withIntermediateDirectories: true)
        try Data(manifestJSON.utf8).write(to: nestedBundle.appendingPathComponent("manifest.json"))
        try Data("module.exports = {};".utf8).write(to: nestedBundle.appendingPathComponent("index.js"))
        try fm.createSymbolicLink(at: subDir.appendingPathComponent("escape.js"), withDestinationURL: outsideSecret)

        let kernelVersion = SemanticVersion(major: 0, minor: 2, patch: 0)
        let nestedReport = PluginPackageValidator.validate(
            bundleURL: nestedBundle,
            currentKernelVersion: kernelVersion,
            allowedCapabilitiesByTier: [:]
        )
        XCTAssertEqual(nestedReport.issues, [.symlinkRejected("subdir/escape.js")])

        // 2. Symlinked contributions.json must be rejected by both validator and O_NOFOLLOW regular-file reader.
        let contribBundle = tempRoot.appendingPathComponent("contrib.weaveplugin", isDirectory: true)
        try fm.createDirectory(at: contribBundle, withIntermediateDirectories: true)
        try Data(manifestJSON.utf8).write(to: contribBundle.appendingPathComponent("manifest.json"))
        try Data("module.exports = {};".utf8).write(to: contribBundle.appendingPathComponent("index.js"))
        try fm.createSymbolicLink(at: contribBundle.appendingPathComponent("contributions.json"), withDestinationURL: outsideSecret)

        let contribReport = PluginPackageValidator.validate(
            bundleURL: contribBundle,
            currentKernelVersion: kernelVersion,
            allowedCapabilitiesByTier: [:]
        )
        XCTAssertEqual(contribReport.issues, [.symlinkRejected("contributions.json")])
        XCTAssertThrowsError(
            try POSIXAtomicFileStore.readRegularFile(
                fileName: "contributions.json",
                inDirectory: contribBundle,
                maxBytes: 256 * 1024
            ),
            "O_NOFOLLOW reader must reject symlinked contributions.json"
        )
    }
}
