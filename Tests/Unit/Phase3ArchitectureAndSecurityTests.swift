import AppKit
import Darwin
import Foundation
import XCTest
@testable import WeavePluginKit
@testable import WeaveKernelCore
@testable import WeaveServices
@testable import WeaveFlowEngine
@testable import WeaveCapturePlugin
@testable import WeaveDeskPlugin

final class Phase3ArchitectureAndSecurityTests: XCTestCase {
    private func makeTempDirectory(label: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("weavepivot-phase3-\(label)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    // MARK: - 1. Shared Primitives, External Asset Helpers & Zero-Coupling Protocol Seam

    func testSharedPrimitivesAndCaptureDeskBackingConformance() async throws {
        // WeaveRGBA color parsing & fallback
        let parsed = WeaveRGBA.parseColor("#3B82F6")
        XCTAssertNotNil(parsed)
        XCTAssertEqual(parsed?.normalized, "#3B82F6")
        XCTAssertEqual(parsed?.rgba.red, 0x3B)
        XCTAssertEqual(parsed?.rgba.green, 0x82)
        XCTAssertEqual(parsed?.rgba.blue, 0xF6)
        XCTAssertNil(WeaveRGBA.parseColor("not-a-color"))

        // WeaveAssetFormatting
        XCTAssertEqual(WeaveAssetFormatting.formattedByteCount(0), "0 B")
        XCTAssertEqual(WeaveAssetFormatting.formattedByteCount(1536), "1.5 KB")

        // ExternalAssetHelpers kind inference
        XCTAssertEqual(ExternalAssetHelpers.inferKind(for: URL(fileURLWithPath: "/tmp/a.png")), .image)
        XCTAssertEqual(ExternalAssetHelpers.inferKind(for: URL(fileURLWithPath: "/tmp/a.zip")), .file)
        XCTAssertEqual(ExternalAssetHelpers.inferKind(for: URL(fileURLWithPath: "/tmp/a.txt")), .file)

        // DeskViewMode typealias points cleanly to CollectionViewMode in WeavePluginKit
        let mode: DeskViewMode = .grid
        XCTAssertEqual(mode, CollectionViewMode.grid)

        // DeskStore conforms to CaptureDeskBacking existential without CapturePlugin depending on DeskPlugin
        let tempDir = try makeTempDirectory(label: "capture-backing")
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let blobStore = ManagedBlobStore(memoryOnlyWithMaxPayloadBytes: 1_048_576)
        let repository = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobStore)
        let taskEngine = TaskEngine()
        let deskStore = await MainActor.run { DeskStore(repository: repository, taskEngine: taskEngine) }
        let backing: any CaptureDeskBacking = deskStore
        let count = await MainActor.run { backing.captureItems.count }
        XCTAssertEqual(count, 0)
    }

    // MARK: - 2. POSIXAtomicFileStore Symlink Safety, Permissions, Byte Cap & Corrupt Backup

    func testPOSIXAtomicFileStoreSymlinkRejectionPermissionsAndCorruptBackup() throws {
        let dir = try makeTempDirectory(label: "posix-atomic")
        defer { try? FileManager.default.removeItem(at: dir) }

        let targetURL = dir.appendingPathComponent("state.json")
        let payload = Data("{\"ok\":true}".utf8)
        try POSIXAtomicFileStore.writeAtomic(payload, to: targetURL)

        var fileStat = stat()
        XCTAssertEqual(lstat(targetURL.path, &fileStat), 0)
        XCTAssertEqual(fileStat.st_mode & 0o777, 0o600)

        var dirStat = stat()
        XCTAssertEqual(lstat(dir.path, &dirStat), 0)
        XCTAssertEqual(dirStat.st_mode & 0o777, 0o700)

        let readBack = try POSIXAtomicFileStore.readRegularFile(at: targetURL, maxBytes: 1024)
        XCTAssertEqual(readBack, payload)

        // Enforce maxBytes ceiling
        XCTAssertThrowsError(try POSIXAtomicFileStore.readRegularFile(at: targetURL, maxBytes: 4)) { error in
            guard case POSIXAtomicFileStoreError.fileTooLarge = error else {
                XCTFail("Expected fileTooLarge, got \(error)")
                return
            }
        }

        // Reject symlink targets on write, read, and delete
        let victim = dir.appendingPathComponent("victim.txt")
        try Data("precious".utf8).write(to: victim)
        let symlinkURL = dir.appendingPathComponent("evil-link.json")
        try FileManager.default.createSymbolicLink(at: symlinkURL, withDestinationURL: victim)

        XCTAssertThrowsError(try POSIXAtomicFileStore.writeAtomic(payload, to: symlinkURL)) { error in
            XCTAssertEqual(error as? POSIXAtomicFileStoreError, .symlinkOrNonRegularFile)
        }
        XCTAssertEqual(try Data(contentsOf: victim), Data("precious".utf8))

        XCTAssertThrowsError(try POSIXAtomicFileStore.readRegularFile(at: symlinkURL, maxBytes: 1024)) { error in
            XCTAssertEqual(error as? POSIXAtomicFileStoreError, .symlinkOrNonRegularFile)
        }

        XCTAssertThrowsError(
            try POSIXAtomicFileStore.deleteRegularFile(fileName: symlinkURL.lastPathComponent, inDirectory: dir)
        ) { error in
            XCTAssertEqual(error as? POSIXAtomicFileStoreError, .symlinkOrNonRegularFile)
        }

        // Corrupt backup preserves regular file with 0o600 and refuses symlinks
        XCTAssertNil(POSIXAtomicFileStore.preserveCorruptBackup(at: symlinkURL))
        let backupURL = POSIXAtomicFileStore.preserveCorruptBackup(at: targetURL)
        XCTAssertNotNil(backupURL)
        XCTAssertFalse(FileManager.default.fileExists(atPath: targetURL.path))
        if let backupURL {
            var backupStat = stat()
            XCTAssertEqual(lstat(backupURL.path, &backupStat), 0)
            XCTAssertEqual(backupStat.st_mode & 0o777, 0o600)
            XCTAssertEqual(try Data(contentsOf: backupURL), payload)
        }
    }

    // MARK: - 3. SettingsStore & WorkflowPersistenceStore Thread Safety + Symlink Rejection

    func testSettingsStoreAndWorkflowStoreConcurrentReadsAndWrites() async throws {
        let dir = try makeTempDirectory(label: "concurrent-stores")
        defer { try? FileManager.default.removeItem(at: dir) }

        let settingsURL = dir.appendingPathComponent("settings.json")
        let settingsStore = SettingsStore(mode: .persistent(fileURL: settingsURL))

        let workflowsURL = dir.appendingPathComponent("workflows.json")
        let workflowStore = WorkflowPersistenceStore(mode: .persistent(fileURL: workflowsURL))

        try await withThrowingTaskGroup(of: Void.self) { group in
            for idx in 0..<16 {
                group.addTask {
                    try settingsStore.update { settings in
                        settings.userSettings.clipboardRetentionDays = 7 + (idx % 20)
                    }
                    _ = settingsStore.current

                    let wf = SerialWorkflowDefinition(
                        name: "WF-\(idx)",
                        steps: [.init(kind: .cleanText(mergeLineWraps: true, trimWhitespace: true, collapseBlankLines: true))]
                    )
                    try workflowStore.save(PersistedWorkflowState(workflows: [wf], runHistory: []))
                    _ = workflowStore.current
                }
            }
            try await group.waitForAll()
        }

        var st = stat()
        XCTAssertEqual(lstat(settingsURL.path, &st), 0)
        XCTAssertEqual(st.st_mode & 0o777, 0o600)
        XCTAssertEqual(lstat(workflowsURL.path, &st), 0)
        XCTAssertEqual(st.st_mode & 0o777, 0o600)
        XCTAssertFalse(workflowStore.current.workflows.isEmpty)

        // Symlink attack against WorkflowPersistenceStore must be blocked
        let victim = dir.appendingPathComponent("external.txt")
        try Data("untouched".utf8).write(to: victim)
        let poisonedURL = dir.appendingPathComponent("poison-wf.json")
        try FileManager.default.createSymbolicLink(at: poisonedURL, withDestinationURL: victim)
        let poisonedStore = WorkflowPersistenceStore(mode: .persistent(fileURL: poisonedURL))
        XCTAssertThrowsError(try poisonedStore.save(PersistedWorkflowState()))
        XCTAssertEqual(try Data(contentsOf: victim), Data("untouched".utf8))
    }

    // MARK: - 4. P1-2 DNS-Rebinding TOCTOU Defense & IP-Pinned Transport

    private struct RecordedDial: Sendable {
        let pinnedIP: String
        let port: UInt16
        let useTLS: Bool
        let tlsServerName: String
    }

    private final class ScriptedPinnedConnection: PinnedNetworkConnection, @unchecked Sendable {
        private let lock = NSLock()
        private var sentData = Data()
        private var chunks: [Data]
        private var closed = false

        init(chunks: [Data]) {
            self.chunks = chunks
        }

        var capturedRequestText: String {
            lock.withLock { String(decoding: sentData, as: UTF8.self) }
        }

        func send(_ data: Data) async throws {
            lock.withLock { sentData.append(data) }
        }

        func receiveChunk(maxLength: Int) async throws -> Data? {
            lock.withLock {
                guard !chunks.isEmpty else { return nil }
                let next = chunks.removeFirst()
                if next.count <= maxLength {
                    return next
                }
                let head = Data(next.prefix(maxLength))
                let tail = Data(next.dropFirst(maxLength))
                chunks.insert(tail, at: 0)
                return head
            }
        }

        func close() {
            lock.withLock { closed = true }
        }
    }

    private final class ScriptedPinnedDialer: PinnedNetworkDialer, @unchecked Sendable {
        private let lock = NSLock()
        private var dials: [RecordedDial] = []
        private var connections: [ScriptedPinnedConnection]
        private var issuedConnections: [ScriptedPinnedConnection] = []

        init(connections: [ScriptedPinnedConnection]) {
            self.connections = connections
        }

        var recordedDials: [RecordedDial] {
            lock.withLock { dials }
        }

        var capturedRequests: [String] {
            lock.withLock { issuedConnections.map(\.capturedRequestText) }
        }

        func connect(
            pinnedIP: String,
            port: UInt16,
            useTLS: Bool,
            tlsServerName: String,
            timeoutSeconds: TimeInterval
        ) async throws -> any PinnedNetworkConnection {
            _ = timeoutSeconds
            return lock.withLock {
                dials.append(RecordedDial(pinnedIP: pinnedIP, port: port, useTLS: useTLS, tlsServerName: tlsServerName))
                let conn = connections.isEmpty ? ScriptedPinnedConnection(chunks: []) : connections.removeFirst()
                issuedConnections.append(conn)
                return conn
            }
        }
    }

    private final class AtomicCounter: @unchecked Sendable {
        private let lock = NSLock()
        private var value = 0
        func increment() -> Int {
            lock.withLock {
                value += 1
                return value
            }
        }
        var current: Int { lock.withLock { value } }
    }

    func testIPPinnedTransportEliminatesDNSRebindingTOCTOUAndSetsSNI() async throws {
        // Hostile DNS: call #1 returns public IP, call #2 would return AWS metadata IP!
        let dnsCalls = AtomicCounter()
        let hostileDNS: PluginNetworkSecurityEvaluator.DNSResolver = { host in
            XCTAssertEqual(host, "api.example.com")
            let attempt = dnsCalls.increment()
            return attempt == 1 ? ["93.184.216.34"] : ["169.254.169.254"]
        }

        let wireResponse = Data("HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: 11\r\n\r\n{\"ok\":true}".utf8)
        let dialer = ScriptedPinnedDialer(connections: [ScriptedPinnedConnection(chunks: [wireResponse])])
        let transport = IPPinnedPluginNetworkTransport(dialer: dialer)

        let pluginID = "com.test.pinned"
        let secrets = PluginSecretStore(mode: .ephemeral)
        try await secrets.setSecret("secret-token-xyz", forKey: "api_key", pluginID: pluginID)

        let gateway = PluginNetworkGateway(
            secretStore: secrets,
            transport: transport,
            dnsResolver: hostileDNS
        )
        let policy = PluginNetworkPolicy(
            domains: [PluginNetworkDomainDeclaration(host: "api.example.com", reasonKey: "r.api")],
            allowLocalhost: false,
            allowUserCustomEndpoints: false
        )
        await gateway.setAuthorization(
            PluginNetworkAuthorization(isEnabled: true, approvedDomains: ["api.example.com"]),
            for: pluginID
        )
        let broker = gateway.broker(for: pluginID, policy: policy)

        let req = PluginHTTPRequest(
            url: URL(string: "https://api.example.com/v1/echo?x=1")!,
            method: .post,
            headers: [
                "Content-Type": "application/json",
                "X-Api-Key": "{{secret:api_key}}",
            ],
            body: Data("{\"hi\":1}".utf8),
            isUserInitiated: true
        )

        let response = try await broker.send(req)
        XCTAssertEqual(response.statusCode, 200)
        XCTAssertEqual(response.body, Data("{\"ok\":true}".utf8))

        // Critical TOCTOU proof: DNS was queried EXACTLY ONCE and socket dialed the vetted IP directly with SNI!
        XCTAssertEqual(dnsCalls.current, 1)
        XCTAssertEqual(dialer.recordedDials.count, 1)
        XCTAssertEqual(dialer.recordedDials[0].pinnedIP, "93.184.216.34")
        XCTAssertEqual(dialer.recordedDials[0].port, 443)
        XCTAssertTrue(dialer.recordedDials[0].useTLS)
        XCTAssertEqual(dialer.recordedDials[0].tlsServerName, "api.example.com")

        let sentHTTP = dialer.capturedRequests[0]
        XCTAssertTrue(sentHTTP.hasPrefix("POST /v1/echo?x=1 HTTP/1.1\r\n"))
        XCTAssertTrue(sentHTTP.contains("Host: api.example.com\r\n"))
        XCTAssertTrue(sentHTTP.contains("X-Api-Key: secret-token-xyz\r\n"))
        XCTAssertTrue(sentHTTP.contains("Connection: close\r\n"))
    }

    func testIPPinnedTransportChunkedDecodingStreamingCapAndCRLFRejection() async throws {
        // 1. Multi-fragment chunked decoding across arbitrary chunk boundaries
        let chunkedFragments = [
            Data("HTTP/1.1 200 OK\r\nTransfer-Encoding: chu".utf8),
            Data("nked\r\nX-Mode: stream\r\n\r\n5\r\nHe".utf8),
            Data("llo\r\n6\r\n World\r\n0\r\n\r\n".utf8),
        ]
        var acc = PinnedHTTPWireCodec.ResponseAccumulator(method: .get, maxResponseBytes: 64)
        for frag in chunkedFragments {
            try acc.append(frag)
        }
        let parsed = try acc.finishEOF()
        XCTAssertEqual(parsed.statusCode, 200)
        XCTAssertEqual(parsed.body, Data("Hello World".utf8))

        // 2. Mid-stream chunked overflow aborts immediately with responseBodyTooLarge
        var cappedAcc = PinnedHTTPWireCodec.ResponseAccumulator(method: .get, maxResponseBytes: 8)
        XCTAssertThrowsError(try cappedAcc.append(Data("HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\nA\r\n0123456789\r\n0\r\n\r\n".utf8))) { error in
            guard case PluginNetworkError.responseBodyTooLarge = error else {
                XCTFail("Expected responseBodyTooLarge, got \(error)")
                return
            }
        }

        // 3. Upfront Content-Length > maxResponseBytes aborts immediately
        var clAcc = PinnedHTTPWireCodec.ResponseAccumulator(method: .get, maxResponseBytes: 8)
        XCTAssertThrowsError(try clAcc.append(Data("HTTP/1.1 200 OK\r\nContent-Length: 999\r\n\r\nabcd".utf8))) { error in
            guard case PluginNetworkError.responseBodyTooLarge = error else {
                XCTFail("Expected responseBodyTooLarge, got \(error)")
                return
            }
        }

        // 4. CRLF header injection rejected
        let target = ValidatedNetworkTarget(
            url: URL(string: "https://api.example.com/")!,
            scheme: "https",
            host: "api.example.com",
            port: 443,
            pinnedIPs: ["93.184.216.34"]
        )
        XCTAssertThrowsError(
            try PinnedHTTPWireCodec.serializeRequest(
                method: .get,
                target: target,
                headers: ["X-Custom": "safe\r\nX-Injected: pwned"],
                body: nil
            )
        ) { error in
            XCTAssertEqual(error as? PluginNetworkError, .transportFailed("invalid_http_header"))
        }
    }

    func testIPPinnedTransportRedirectsStripCrossOriginSecretsAndBlockDowngradeAndLoop() async throws {
        let dnsMap: [String: [String]] = [
            "api.example.com": ["93.184.216.34"],
            "hooks.example.org": ["93.184.216.35"],
        ]
        let dns: PluginNetworkSecurityEvaluator.DNSResolver = { host in dnsMap[host] ?? [] }
        let pluginID = "com.test.redir"

        let hop1 = Data("HTTP/1.1 302 Found\r\nLocation: https://hooks.example.org/done\r\nContent-Length: 0\r\n\r\n".utf8)
        let hop2 = Data("HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\nOK".utf8)
        let dialer = ScriptedPinnedDialer(connections: [
            ScriptedPinnedConnection(chunks: [hop1]),
            ScriptedPinnedConnection(chunks: [hop2]),
        ])
        let secrets = PluginSecretStore(mode: .ephemeral)
        try await secrets.setSecret("top-secret-key", forKey: "k", pluginID: pluginID)
        let gateway = PluginNetworkGateway(
            secretStore: secrets,
            transport: IPPinnedPluginNetworkTransport(dialer: dialer),
            dnsResolver: dns
        )
        let policy = PluginNetworkPolicy(
            domains: [
                PluginNetworkDomainDeclaration(host: "api.example.com", reasonKey: "r.api"),
                PluginNetworkDomainDeclaration(host: "hooks.example.org", reasonKey: "r.hooks"),
            ],
            allowLocalhost: false,
            allowUserCustomEndpoints: false
        )
        await gateway.setAuthorization(
            PluginNetworkAuthorization(isEnabled: true, approvedDomains: ["api.example.com", "hooks.example.org"]),
            for: pluginID
        )
        let broker = gateway.broker(for: pluginID, policy: policy)

        let req = PluginHTTPRequest(
            url: URL(string: "https://api.example.com/start")!,
            method: .post,
            headers: [
                "Authorization": "Bearer initial-token",
                "Cookie": "sid=abc",
                "X-Safe": "keep-me",
                "X-Secret-Key": "{{secret:k}}",
            ],
            body: Data("secret-body".utf8),
            isUserInitiated: true
        )

        let resp = try await broker.send(req)
        XCTAssertEqual(resp.statusCode, 200)
        XCTAssertEqual(resp.body, Data("OK".utf8))
        XCTAssertEqual(dialer.recordedDials.count, 2)
        XCTAssertEqual(dialer.recordedDials[1].pinnedIP, "93.184.216.35")
        XCTAssertEqual(dialer.recordedDials[1].tlsServerName, "hooks.example.org")

        // Verify cross-origin hop #2 stripped Authorization, Cookie, and Keychain-injected secret header & switched to GET
        let secondRequest = dialer.capturedRequests[1]
        XCTAssertTrue(secondRequest.hasPrefix("GET /done HTTP/1.1\r\n"))
        XCTAssertFalse(secondRequest.contains("initial-token"))
        XCTAssertFalse(secondRequest.contains("sid=abc"))
        XCTAssertFalse(secondRequest.contains("top-secret-key"))
        XCTAssertFalse(secondRequest.contains("secret-body"))
        XCTAssertTrue(secondRequest.contains("X-Safe: keep-me\r\n"))

        // Verify HTTPS -> HTTP downgrade redirect is blocked
        let downgradeDialer = ScriptedPinnedDialer(connections: [
            ScriptedPinnedConnection(chunks: [
                Data("HTTP/1.1 302 Found\r\nLocation: http://api.example.com/insecure\r\nContent-Length: 0\r\n\r\n".utf8)
            ])
        ])
        let downgradeGateway = PluginNetworkGateway(
            secretStore: secrets,
            transport: IPPinnedPluginNetworkTransport(dialer: downgradeDialer),
            dnsResolver: dns
        )
        await downgradeGateway.setAuthorization(
            PluginNetworkAuthorization(isEnabled: true, approvedDomains: ["api.example.com"]),
            for: pluginID
        )
        let downgradeBroker = downgradeGateway.broker(for: pluginID, policy: policy)
        do {
            _ = try await downgradeBroker.send(
                PluginHTTPRequest(url: URL(string: "https://api.example.com/start")!, method: .get, isUserInitiated: true)
            )
            XCTFail("Expected httpsRequired on downgrade redirect")
        } catch let error as PluginNetworkError {
            XCTAssertEqual(error, .httpsRequired)
        }

        // Verify >5 redirect loop aborts with too_many_redirects
        let loopResp = Data("HTTP/1.1 302 Found\r\nLocation: https://api.example.com/loop\r\nContent-Length: 0\r\n\r\n".utf8)
        let loopDialer = ScriptedPinnedDialer(connections: (0..<7).map { _ in ScriptedPinnedConnection(chunks: [loopResp]) })
        let loopGateway = PluginNetworkGateway(
            secretStore: secrets,
            transport: IPPinnedPluginNetworkTransport(dialer: loopDialer),
            dnsResolver: dns
        )
        await loopGateway.setAuthorization(
            PluginNetworkAuthorization(isEnabled: true, approvedDomains: ["api.example.com"]),
            for: pluginID
        )
        let loopBroker = loopGateway.broker(for: pluginID, policy: policy)
        do {
            _ = try await loopBroker.send(
                PluginHTTPRequest(url: URL(string: "https://api.example.com/loop")!, method: .get, isUserInitiated: true)
            )
            XCTFail("Expected too_many_redirects")
        } catch let error as PluginNetworkError {
            XCTAssertEqual(error, .transportFailed("too_many_redirects"))
        }
    }

    // MARK: - 5. Newly-Covered Host / App Utility Surface (Eliminating 23-File Test Blind Spot)

    func testHostUtilitiesCompiledAndExecutableInTestTarget() {
        // ShellL10n (previously untested)
        let fallback = ShellL10n.text("phase3.nonexistent.key", language: .en)
        XCTAssertEqual(fallback, "phase3.nonexistent.key")

        #if DEBUG
        // ShellProcessMetrics (previously untested)
        let metrics = ShellProcessMetrics.sample()
        XCTAssertGreaterThanOrEqual(metrics.cpu, 0)
        XCTAssertNotNil(metrics.residentBytes)
        #endif
    }
}
