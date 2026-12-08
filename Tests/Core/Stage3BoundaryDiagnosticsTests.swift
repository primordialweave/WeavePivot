import CoreGraphics
import CoreMedia
import Darwin
import Foundation
import os
import SQLite3
import XCTest
@testable import WeavePluginKit
@testable import WeaveKernelCore
@testable import WeaveServices
@testable import WeaveFlowEngine

@MainActor
final class Stage3BoundaryDiagnosticsTests: XCTestCase {
    private final class DiagnosticCollector: @unchecked Sendable {
        private let lock = OSAllocatedUnfairLock(initialState: [WeaveBoundaryDiagnosticEvent]())

        func append(_ event: WeaveBoundaryDiagnosticEvent) {
            lock.withLock { $0.append(event) }
        }

        func snapshot() -> [WeaveBoundaryDiagnosticEvent] {
            lock.withLock { $0 }
        }
    }

    private func makeTempDirectory(prefix: String = "weave-s3w2-diag") throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(prefix)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func makeSolidPNGData(width: Int = 2, height: Int = 2) throws -> Data {
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            throw NSError(domain: "Stage3BoundaryDiagnosticsTests", code: 1)
        }
        ctx.setFillColor(red: 0.14, green: 0.56, blue: 0.43, alpha: 1.0)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        guard let cg = ctx.makeImage(), let png = ThumbnailService.encodePNG(from: cg) else {
            throw NSError(domain: "Stage3BoundaryDiagnosticsTests", code: 2)
        }
        return png
    }

    // MARK: - 1. Cancellation Suppression

    func testCancellationErrorsAreAlwaysSuppressed() {
        let collector = DiagnosticCollector()
        let token = WeaveBoundaryDiagnostics.addObserver { collector.append($0) }
        defer { token.cancel() }

        let cancelledErrors: [any Error] = [
            CancellationError(),
            URLError(.cancelled),
            CocoaError(.userCancelled),
            NSError(domain: NSURLErrorDomain, code: NSURLErrorCancelled),
            NSError(domain: NSCocoaErrorDomain, code: NSUserCancelledError),
            NSError(domain: NSPOSIXErrorDomain, code: Int(ECANCELED)),
            NSError(
                domain: "com.example.wrapper",
                code: 99,
                userInfo: [NSUnderlyingErrorKey: NSError(domain: NSURLErrorDomain, code: NSURLErrorCancelled)]
            ),
        ]

        for err in cancelledErrors {
            XCTAssertNil(
                WeaveBoundaryDiagnostics.record(err, domain: .xpc, operation: "test.cancelFalse", suppressNotFound: false)
            )
            XCTAssertNil(
                WeaveBoundaryDiagnostics.record(err, domain: .jsc, operation: "test.cancelTrue", suppressNotFound: true)
            )
        }

        XCTAssertTrue(collector.snapshot().isEmpty)
    }

    // MARK: - 2. Expected Missing-File / Cache-Miss Suppression vs Real Faults

    func testSuppressNotFoundDistinguishesBenignMissesFromRealFailures() {
        let collector = DiagnosticCollector()
        let token = WeaveBoundaryDiagnostics.addObserver { collector.append($0) }
        defer { token.cancel() }

        let notFoundErrors: [any Error] = [
            CocoaError(.fileReadNoSuchFile),
            CocoaError(.fileNoSuchFile),
            POSIXError(.ENOENT),
            NSError(domain: NSCocoaErrorDomain, code: 260),
            NSError(domain: NSCocoaErrorDomain, code: 4),
            NSError(domain: NSPOSIXErrorDomain, code: Int(ENOENT)),
            POSIXAtomicFileStoreError.fileNotFound,
            POSIXAtomicFileStoreError.posix(ENOENT),
            ManagedBlobStoreError.missingBlob,
            ManagedBlobStoreError.posix(ENOENT),
            NSError(
                domain: "com.example.wrapper",
                code: 12,
                userInfo: [NSUnderlyingErrorKey: NSError(domain: NSPOSIXErrorDomain, code: Int(ENOENT))]
            ),
        ]

        for err in notFoundErrors {
            XCTAssertNil(
                WeaveBoundaryDiagnostics.record(
                    err,
                    domain: .thumbnail,
                    operation: "test.cacheMissSuppressed",
                    suppressNotFound: true
                )
            )
        }
        XCTAssertTrue(collector.snapshot().isEmpty)

        // When suppressNotFound is false, missing file errors ARE recorded.
        let nonSuppressed = WeaveBoundaryDiagnostics.record(
            CocoaError(.fileReadNoSuchFile),
            domain: .thumbnail,
            operation: "test.cacheMissRecordedWhenNotSuppressed",
            suppressNotFound: false
        )
        XCTAssertNotNil(nonSuppressed)

        // Real permission / corruption / POSIX access errors are NEVER suppressed even with suppressNotFound: true.
        let realErrors: [(any Error, String)] = [
            (CocoaError(.fileReadNoPermission), "test.realNoPermission"),
            (CocoaError(.coderReadCorrupt), "test.realCoderCorrupt"),
            (POSIXError(.EACCES), "test.realPOSIXAccess"),
        ]
        for (err, op) in realErrors {
            let emitted = WeaveBoundaryDiagnostics.record(
                err,
                domain: .settings,
                operation: op,
                suppressNotFound: true
            )
            XCTAssertNotNil(emitted)
        }

        let recorded = collector.snapshot()
        XCTAssertEqual(
            recorded.map(\.operation),
            [
                "test.cacheMissRecordedWhenNotSuppressed",
                "test.realNoPermission",
                "test.realCoderCorrupt",
                "test.realPOSIXAccess",
            ]
        )
    }

    // MARK: - 3. Strict Privacy Redaction

    func testStrictPrivacyRedactionEliminatesAllSensitiveSubstrings() {
        let collector = DiagnosticCollector()
        let token = WeaveBoundaryDiagnostics.addObserver { collector.append($0) }
        defer { token.cancel() }

        let pemLine = "-----BEGIN " + "PRIVATE KEY-----"
        let homePath = "/" + "Users" + "/alice/Documents/SecretReport.pdf"
        let fileURLPath = "file:///" + "Users" + "/alice/Desktop/Payroll2026.xlsx"
        let varPath = "/var/folders/ab/secret-work/draft.txt"
        let tmpPath = "/tmp/private-export.zip"
        let urlWithQuery = "https://example.com/auth?token=sk-live-123456"
        let syntheticAPIKey = "sk-proj-EXAMPLE1234567890abcdefghij123456"
        let bearerToken = "Bearer eyJhbGciOiJIUzI1NiJ9.EXAMPLE1234567890abcdefghij.sig1234"
        let email = "alice.chen@corp.example"
        let curlyFile = "“QuarterlyMergerPlan.pdf”"
        let clipboardBody = "TopSecretClipboardPayload42"

        let sensitiveFragments = [
            "alice",
            "SecretReport.pdf",
            "Payroll2026.xlsx",
            "secret-work",
            "draft.txt",
            "private-export.zip",
            "sk-live-123456",
            "token=",
            "EXAMPLE1234567890",
            "eyJhbGciOiJIUzI1NiJ9",
            "alice.chen@corp.example",
            "QuarterlyMergerPlan.pdf",
            clipboardBody,
            "PRIVATE KEY",
        ]

        let singleInputs: [(String, String)] = [
            ("Failed to open \(homePath)", "test.homePath"),
            ("Unreadable URL \(fileURLPath)", "test.fileURL"),
            ("Staging failed at \(varPath)", "test.varPath"),
            ("Archive error at \(tmpPath)", "test.tmpPath"),
            ("Auth redirect failed for \(urlWithQuery)", "test.urlQuery"),
            ("Key error \(syntheticAPIKey) \(bearerToken)", "test.tokens"),
            ("Owner contact \(email) key \(pemLine)", "test.emailAndPem"),
            ("The file \(curlyFile) couldn’t be opened.", "test.curlyQuotedFilename"),
            ("Invalid clipboard payload \"\(clipboardBody)\"", "test.quotedClipboardBody"),
        ]

        for (desc, op) in singleInputs {
            let err = NSError(
                domain: "com.example.weavepivot.test",
                code: -42,
                userInfo: [NSLocalizedDescriptionKey: desc]
            )
            let event = WeaveBoundaryDiagnostics.record(err, domain: .workflow, operation: op)
            XCTAssertNotNil(event)
            if let event {
                XCTAssertEqual(event.domain, .workflow)
                XCTAssertEqual(event.operation, op)
                XCTAssertEqual(event.errorDomain, "com.example.weavepivot.test")
                XCTAssertEqual(event.errorCode, -42)
                XCTAssertFalse(event.errorType.isEmpty)
                for secret in sensitiveFragments {
                    XCTAssertFalse(
                        event.redactedSummary.contains(secret),
                        "Leaked sensitive substring '\(secret)' in summary: \(event.redactedSummary)"
                    )
                }
            }
        }

        // Combined high-density payload
        let combinedDesc = "\(homePath) \(fileURLPath) \(varPath) \(tmpPath) \(urlWithQuery) \(syntheticAPIKey) \(email) \(curlyFile) \"\(clipboardBody)\""
        let combinedErr = NSError(
            domain: NSCocoaErrorDomain,
            code: 257,
            userInfo: [NSLocalizedDescriptionKey: combinedDesc]
        )
        let combinedEvent = WeaveBoundaryDiagnostics.record(combinedErr, domain: .plugin, operation: "test.combined")
        XCTAssertNotNil(combinedEvent)
        if let combinedEvent {
            for secret in sensitiveFragments {
                XCTAssertFalse(
                    combinedEvent.redactedSummary.contains(secret),
                    "Leaked '\(secret)' in combined summary: \(combinedEvent.redactedSummary)"
                )
            }
        }

        // Preserve LogRedactor.redact contract on home paths & URL queries
        let redactedDirect = LogRedactor.redact("Failed at \(homePath) and \(urlWithQuery) for \(email)")
        XCTAssertTrue(redactedDirect.contains(LogRedactor.redactedHomeToken))
        XCTAssertFalse(redactedDirect.contains("alice"))
        XCTAssertFalse(redactedDirect.contains("SecretReport.pdf"))
        XCTAssertFalse(redactedDirect.contains("sk-live-123456"))
        XCTAssertFalse(redactedDirect.contains("alice.chen@corp.example"))

        // Contraction preservation check
        let contraction = LogRedactor.redactBoundarySummary("The file \(curlyFile) couldn’t be opened.")
        XCTAssertTrue(contraction.contains("couldn’t"))
        XCTAssertFalse(contraction.contains("QuarterlyMergerPlan.pdf"))

        XCTAssertEqual(collector.snapshot().count, singleInputs.count + 1)
    }

    // MARK: - 4. Real Core Boundary Integration Tests

    func testWorkflowPersistenceStoreCorruptJSONRecordsRedactedDiagnosticAndDegradesSafely() throws {
        let tempDir = try makeTempDirectory(prefix: "weave-s3w2-wf")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let collector = DiagnosticCollector()
        let token = WeaveBoundaryDiagnostics.addObserver { collector.append($0) }
        defer { token.cancel() }

        // First-run missing workflows file must be silently suppressed (0 diagnostics)
        let missingFile = tempDir.appendingPathComponent("missing-workflows.json")
        let emptyStore = WorkflowPersistenceStore(mode: .persistent(fileURL: missingFile))
        let defaultWorkflowIDs = PersistedWorkflowState().workflows.map(\.id)
        XCTAssertEqual(emptyStore.current.workflows.map(\.id), defaultWorkflowIDs)
        XCTAssertTrue(emptyStore.current.runHistory.isEmpty)
        XCTAssertTrue(collector.snapshot().isEmpty)

        // Corrupt workflows JSON must emit a redacted .workflow diagnostic and degrade to default state
        let corruptFile = tempDir.appendingPathComponent("secret-workflows.json")
        try Data("{corrupt-json".utf8).write(to: corruptFile)
        let degradedStore = WorkflowPersistenceStore(mode: .persistent(fileURL: corruptFile))
        XCTAssertEqual(degradedStore.current.workflows.map(\.id), defaultWorkflowIDs)
        XCTAssertTrue(degradedStore.current.runHistory.isEmpty)

        let events = collector.snapshot()
        XCTAssertEqual(events.count, 1)
        XCTAssertEqual(events.first?.domain, .workflow)
        XCTAssertEqual(events.first?.operation, "persistence.decodeWorkflows")
        if let summary = events.first?.redactedSummary {
            XCTAssertFalse(summary.contains(tempDir.path))
            XCTAssertFalse(summary.contains("secret-workflows.json"))
        }
    }

    func testSQLiteRepositoryCorruptJSONDecodeRecordsDiagnosticAndDegradesSafely() async throws {
        let tempDir = try makeTempDirectory(prefix: "weave-s3w2-sql")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let collector = DiagnosticCollector()
        let token = WeaveBoundaryDiagnostics.addObserver { collector.append($0) }
        defer { token.cancel() }

        XCTAssertEqual(SQLiteAssetRepository.decodeStringListJSON("{not-an-array"), [])
        XCTAssertEqual(SQLiteAssetRepository.decodeTagsJSON("{\"bad\":1}"), [])

        let dbURL = tempDir.appendingPathComponent("assets.sqlite")
        let blobDir = tempDir.appendingPathComponent("blobs", isDirectory: true)
        let repo = try SQLiteAssetRepository(
            mode: .persistent(databaseURL: dbURL),
            blobStore: ManagedBlobStore(mode: .persistent(rootURL: blobDir))
        )
        var asset = WeaveAsset(
            kind: .text,
            scopes: [.deskResident],
            payloadLocation: .inlineText("Hello"),
            contentFingerprint: "s3w2-corrupt-tags-test",
            tags: ["alpha"]
        )
        asset = try await repo.upsert(asset)

        // Corrupt `tags_json` directly on disk to exercise full SQLite query decode fallback
        await repo.close()
        var rawDB: OpaquePointer?
        XCTAssertEqual(sqlite3_open_v2(dbURL.path, &rawDB, SQLITE_OPEN_READWRITE, nil), SQLITE_OK)
        if let rawDB {
            defer { sqlite3_close(rawDB) }
            var stmt: OpaquePointer?
            XCTAssertEqual(
                sqlite3_prepare_v2(rawDB, "UPDATE assets SET tags_json = '{corrupt' WHERE id = ?;", -1, &stmt, nil),
                SQLITE_OK
            )
            if let stmt {
                defer { sqlite3_finalize(stmt) }
                let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
                _ = asset.id.uuidString.withCString { ptr in
                    sqlite3_bind_text(stmt, 1, ptr, -1, transient)
                }
                XCTAssertEqual(sqlite3_step(stmt), SQLITE_DONE)
                XCTAssertEqual(sqlite3_changes(rawDB), 1)
            }
        }

        let reopened = try SQLiteAssetRepository(
            mode: .persistent(databaseURL: dbURL),
            blobStore: ManagedBlobStore(mode: .persistent(rootURL: blobDir))
        )
        let fetched = try await reopened.query(AssetQuery(scope: .deskResident, limit: 10))
        await reopened.close()

        XCTAssertEqual(fetched.count, 1)
        XCTAssertEqual(fetched.first?.tags, [])

        let ops = collector.snapshot().filter { $0.domain == .sqlite }.map(\.operation)
        XCTAssertTrue(ops.contains("queries.decodeStringListJSON"))
        XCTAssertEqual(ops.filter { $0 == "queries.decodeTagsJSON" }.count, 2)
    }

    func testThumbnailServiceSuppressesDiskCacheMissAndRecordsCorruptVideoDecodeFailure() async throws {
        let tempDir = try makeTempDirectory(prefix: "weave-s3w2-thumb")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let collector = DiagnosticCollector()
        let token = WeaveBoundaryDiagnostics.addObserver { collector.append($0) }
        defer { token.cancel() }

        let dbURL = tempDir.appendingPathComponent("thumb.sqlite")
        let blobDir = tempDir.appendingPathComponent("blobs", isDirectory: true)
        let cacheDir = tempDir.appendingPathComponent("thumb-cache", isDirectory: true)
        let repo = try SQLiteAssetRepository(
            mode: .persistent(databaseURL: dbURL),
            blobStore: ManagedBlobStore(mode: .persistent(rootURL: blobDir))
        )
        let service = ThumbnailService(mode: .persistent(cacheDirectory: cacheDir))

        // Valid PNG asset: initial persistent disk cache miss MUST NOT emit diskCache.read diagnostics
        let pngData = try makeSolidPNGData()
        let blobID = UUID()
        let pngAsset = WeaveAsset(
            kind: .image,
            scopes: [.deskResident],
            payloadLocation: .managedBlob(blobID: blobID, fileExtension: "png"),
            contentFingerprint: "s3w2-valid-png"
        )
        _ = try await repo.publishManagedAssets([
            SQLiteAssetRepository.ManagedAssetDraft(
                asset: pngAsset,
                title: "Valid PNG",
                searchText: "Valid PNG",
                blobData: pngData
            )
        ])

        let renderedPNG = await service.thumbnailData(for: pngAsset, repository: repo, maxPixelSize: 64)
        XCTAssertNotNil(renderedPNG)
        XCTAssertFalse(
            collector.snapshot().contains(where: { $0.domain == .thumbnail && $0.operation == "diskCache.read" })
        )

        // Corrupt external MP4 file: must degrade to nil and record a redacted .thumbnail diagnostic
        let corruptMP4URL = tempDir.appendingPathComponent("secret-clip.mp4")
        try Data("not-a-valid-mp4-container".utf8).write(to: corruptMP4URL)
        let corruptThumb = await service.thumbnailData(forFilePath: corruptMP4URL.path, maxPixelSize: 120)
        XCTAssertNil(corruptThumb)

        await repo.close()

        let thumbEvents = collector.snapshot().filter { $0.domain == .thumbnail }
        XCTAssertFalse(thumbEvents.isEmpty)
        for event in thumbEvents {
            XCTAssertFalse(event.redactedSummary.contains(tempDir.path))
            XCTAssertFalse(event.redactedSummary.contains("secret-clip.mp4"))
            XCTAssertFalse(event.redactedSummary.contains("secret-clip"))
        }
    }

    // MARK: - 5. Observer Lifecycle & Concurrent Recording Safety

    func testObserverTokenCancellationAndConcurrentRecordingSafety() async {
        let activeCollector = DiagnosticCollector()
        let cancelledCollector = DiagnosticCollector()

        let activeToken = WeaveBoundaryDiagnostics.addObserver { activeCollector.append($0) }
        let cancelledToken = WeaveBoundaryDiagnostics.addObserver { cancelledCollector.append($0) }
        defer {
            activeToken.cancel()
            cancelledToken.cancel()
        }

        cancelledToken.cancel()
        cancelledToken.cancel()

        await withTaskGroup(of: Void.self) { group in
            for idx in 0..<24 {
                group.addTask {
                    let err = NSError(
                        domain: "com.example.concurrency",
                        code: idx,
                        userInfo: [NSLocalizedDescriptionKey: "Concurrent fault \(idx) at /Users/alice/file.txt"]
                    )
                    let emitted = WeaveBoundaryDiagnostics.record(
                        err,
                        domain: .plugin,
                        operation: "test.concurrent"
                    )
                    XCTAssertNotNil(emitted)
                    XCTAssertFalse(emitted?.redactedSummary.contains("alice") ?? true)
                }
            }
        }

        XCTAssertTrue(cancelledCollector.snapshot().isEmpty)
        XCTAssertEqual(activeCollector.snapshot().count, 24)
    }

    // MARK: - 6. Stage 3 Rework Adversarial Privacy & Video Cancellation Regressions

    func testBoundaryDiagnosticsProducesZeroPrivacyDeterministicSummaryForUntrustedLocalizedErrors() {
        let collector = DiagnosticCollector()
        let token = WeaveBoundaryDiagnostics.addObserver { collector.append($0) }
        defer { token.cancel() }

        let userSecretHome = "/" + "Users" + "/alice/Library/Application Support/WeavePivot/Plugins/SecretPlugin/worker"
        let workerErr = JSCWorkerProcessError.workerError(
            "TypeError: invalid JSON near user secret clipboard payload PIN 884210"
        )
        let workerEvent = WeaveBoundaryDiagnostics.record(workerErr, domain: .jsc, operation: "test.workerError")
        XCTAssertEqual(workerEvent?.redactedSummary, "JSCWorkerProcessError.workerError")
        for leaked in ["TypeError", "invalid JSON", "user secret", "clipboard", "payload", "884210"] {
            XCTAssertFalse(workerEvent?.redactedSummary.contains(leaked) ?? true)
        }

        let execErr = JSCWorkerProcessError.executableUnavailable(userSecretHome)
        let execEvent = WeaveBoundaryDiagnostics.record(execErr, domain: .jsc, operation: "test.execUnavailable")
        XCTAssertEqual(execEvent?.redactedSummary, "JSCWorkerProcessError.executableUnavailable")
        for leaked in ["alice", "Application Support", "WeavePivot", "SecretPlugin", "worker"] {
            XCTAssertFalse(execEvent?.redactedSummary.contains(leaked) ?? true)
        }

        let cjkBundleErr = PluginCatalogError.unreadableBundle("工资条合同.pdf")
        let cjkBundleEvent = WeaveBoundaryDiagnostics.record(cjkBundleErr, domain: .plugin, operation: "test.unreadablePdf")
        XCTAssertEqual(cjkBundleEvent?.redactedSummary, "PluginCatalogError.unreadableBundle")
        XCTAssertFalse(cjkBundleEvent?.redactedSummary.contains("工资条合同.pdf") ?? true)
        XCTAssertFalse(cjkBundleEvent?.redactedSummary.contains("工资条") ?? true)

        let cjkPluginErr = PluginCatalogError.unreadableBundle("我的机密插件.weaveplugin")
        let cjkPluginEvent = WeaveBoundaryDiagnostics.record(cjkPluginErr, domain: .plugin, operation: "test.unreadablePlugin")
        XCTAssertEqual(cjkPluginEvent?.redactedSummary, "PluginCatalogError.unreadableBundle")
        XCTAssertFalse(cjkPluginEvent?.redactedSummary.contains("我的机密插件.weaveplugin") ?? true)

        let cjkSymlinkErr = PluginCatalogError.symlinkRejected("Contents/私密目录/工资条")
        let cjkSymlinkEvent = WeaveBoundaryDiagnostics.record(cjkSymlinkErr, domain: .plugin, operation: "test.symlinkRel")
        XCTAssertEqual(cjkSymlinkEvent?.redactedSummary, "PluginCatalogError.symlinkRejected")
        for leaked in ["Contents", "私密目录", "工资条"] {
            XCTAssertFalse(cjkSymlinkEvent?.redactedSummary.contains(leaked) ?? true)
        }

        let arbitraryLocalizedErr = NSError(
            domain: "com.example.untrusted",
            code: 9001,
            userInfo: [NSLocalizedDescriptionKey: "My secret bank PIN is 884210 and salary is 500000"]
        )
        let arbitraryEvent = WeaveBoundaryDiagnostics.record(arbitraryLocalizedErr, domain: .xpc, operation: "test.unquotedBody")
        XCTAssertEqual(arbitraryEvent?.redactedSummary, "com.example.untrusted#9001")
        for leaked in ["secret", "bank", "PIN", "884210", "salary", "500000"] {
            XCTAssertFalse(arbitraryEvent?.redactedSummary.contains(leaked) ?? true)
        }

        let pathInDomainErr = NSError(
            domain: "/" + "Users" + "/alice/secret",
            code: 7,
            userInfo: [NSLocalizedDescriptionKey: "Raw payload"]
        )
        let domainEvent = WeaveBoundaryDiagnostics.record(pathInDomainErr, domain: .settings, operation: "test.pathInDomain")
        XCTAssertEqual(domainEvent?.errorDomain, "opaque")
        XCTAssertEqual(domainEvent?.redactedSummary, "opaque#7")
        XCTAssertFalse(domainEvent?.errorDomain.contains("alice") ?? true)
        XCTAssertFalse(domainEvent?.redactedSummary.contains("secret") ?? true)

        XCTAssertEqual(collector.snapshot().count, 7)
    }

    func testLogRedactorClosesAllFourAdversarialBypassClassesAndPreservesSafeText() {
        let base64BodyA = "MIIEvQIBADANBgkqhkiG9w0BAQEFAASCBKcwggSjAgEAAoIBAQ"
        let base64BodyB = "ABCD1234EFGH5678IJKL9012MNOP3456QRST7890=="
        let pemBegin = "-----BEGIN " + "PRIVATE KEY-----"
        let pemRsaBegin = "-----BEGIN RSA " + "PRIVATE KEY-----"
        let pemEnd = "-----END " + "PRIVATE KEY-----"

        let fullPem = "Bad key: " + pemBegin + "\n" + base64BodyA + "\n" + base64BodyB + "\n" + pemEnd
        let truncMultilinePem = "Bad key: " + pemRsaBegin + "\n" + base64BodyA + "\n" + base64BodyB + "\nfailed to parse"
        let truncInlinePem = "Bad key: " + pemBegin + " " + base64BodyA + " failed to parse"

        for pemInput in [fullPem, truncMultilinePem, truncInlinePem] {
            for output in [LogRedactor.redactUnbounded(pemInput), LogRedactor.redactBoundarySummary(pemInput)] {
                XCTAssertTrue(output.contains("<REDACTED_KEY>"), "Missing PEM token in: \(output)")
                XCTAssertFalse(output.contains(base64BodyA), "Leaked PEM Base64 body A in: \(output)")
                XCTAssertFalse(output.contains(base64BodyB), "Leaked PEM Base64 body B in: \(output)")
                XCTAssertFalse(output.contains("PRIVATE KEY"), "Leaked PEM header in: \(output)")
            }
        }

        let spacedCases: [(String, [String])] = [
            (
                "Failed to open " + "/" + "Users" + "/alice/Library/Application Support/WeavePivot/Preferences/backup.json",
                ["alice", "Application Support", "WeavePivot", "Preferences", "backup.json"]
            ),
            (
                "Missing ~/My Documents/Q4 财务.pdf",
                ["My Documents", "Q4 财务.pdf", "财务"]
            ),
            (
                "Key at /Volumes/Secret Drive/key.pem",
                ["Secret Drive", "key.pem"]
            ),
            (
                "Failed to open " + "/" + "Users" + "/alice smith/My Docs/Secret Bank Statement.pdf",
                ["alice", "smith", "My Docs", "Secret Bank Statement.pdf"]
            ),
            (
                "Failed to open " + "/" + "Users" + "/alice/Library/Application Support",
                ["alice", "Application Support"]
            ),
            (
                "Open failed: file:///" + "Users" + "/alice smith/My Docs/secret.pdf",
                ["alice", "smith", "My Docs", "secret.pdf"]
            ),
            (
                "Open failed: file:///Volumes/Secret Drive/Q4 财务.pdf",
                ["Secret Drive", "Q4 财务.pdf", "财务"]
            ),
        ]

        for (input, forbidden) in spacedCases {
            for output in [LogRedactor.redactUnbounded(input), LogRedactor.redactBoundarySummary(input)] {
                for fragment in forbidden {
                    XCTAssertFalse(output.contains(fragment), "Leaked '\(fragment)' in: \(output)")
                }
            }
        }

        let cjkAndRelativeCases: [(String, [String])] = [
            ("Cannot decode 工资条合同.pdf or 机密报价.docx", ["工资条合同.pdf", "机密报价.docx", "工资条", "机密报价"]),
            ("Missing /文档/财务机密/工资条.pdf", ["文档", "财务机密", "工资条.pdf"]),
            ("Bundle could not be read for digest computation: 我的机密插件.weaveplugin", ["我的机密插件.weaveplugin", "机密插件"]),
            ("Symlink rejected during bundle digest computation: Contents/私密目录/工资条", ["Contents", "私密目录", "工资条"]),
            ("Bundle could not be read: Secrets/Finance/quarterly_plan", ["Secrets", "Finance", "quarterly_plan"]),
            ("Support/WeavePivot/Preferences/backup.json", ["Support", "WeavePivot", "Preferences", "backup.json"]),
        ]

        for (input, forbidden) in cjkAndRelativeCases {
            for output in [LogRedactor.redactUnbounded(input), LogRedactor.redactBoundarySummary(input)] {
                for fragment in forbidden {
                    XCTAssertFalse(output.contains(fragment), "Leaked '\(fragment)' in: \(output)")
                }
            }
        }

        let tokenSamples = [
            "sk_live_" + "51ABC1234567890xyz",
            "sk_test_" + "99XYZ000111222",
            "pk_live_" + "EXAMPLE123456",
            "rk_live_" + "EXAMPLE987654",
        ]
        for tokenSample in tokenSamples {
            let input = "Leaked \(tokenSample) in request"
            for output in [LogRedactor.redactUnbounded(input), LogRedactor.redactBoundarySummary(input)] {
                XCTAssertTrue(output.contains(LogRedactor.redactedSecretToken), "Expected secret redaction in: \(output)")
                XCTAssertFalse(output.contains(tokenSample), "Leaked secret token in: \(output)")
            }
        }

        let nestedCurly = "The file ““机密”合同.pdf” couldn’t be opened."
        let unbalancedCurly = "The file “机密”合同.pdf” couldn’t be opened."
        for input in [nestedCurly, unbalancedCurly] {
            for output in [LogRedactor.redactUnbounded(input), LogRedactor.redactBoundarySummary(input)] {
                XCTAssertTrue(output.contains("couldn’t"), "Expected contraction preservation in: \(output)")
                XCTAssertFalse(output.contains("机密"), "Leaked nested curly payload in: \(output)")
                XCTAssertFalse(output.contains("合同.pdf"), "Leaked trailing filename in: \(output)")
            }
        }

        let possessiveAscii = "Failed at 'Alice's secret.pdf'"
        let possessiveCurly = "Failed at ‘Alice’s secret.pdf’"
        for input in [possessiveAscii, possessiveCurly] {
            for output in [LogRedactor.redactUnbounded(input), LogRedactor.redactBoundarySummary(input)] {
                XCTAssertFalse(output.contains("Alice"), "Leaked possessive prefix in: \(output)")
                XCTAssertFalse(output.contains("secret.pdf"), "Leaked possessive filename in: \(output)")
            }
        }

        let safeInputs = [
            "The operation couldn’t complete because you don't have permission.",
            "Timeout after 30 seconds (HTTP 504, retry 3/5) on 2026/12/07 read/write 587/587",
            "12345678",
        ]
        for safe in safeInputs {
            XCTAssertEqual(LogRedactor.redactUnbounded(safe), safe)
            XCTAssertEqual(LogRedactor.redactBoundarySummary(safe), safe)
        }
    }

    nonisolated func testThumbnailVideoFrameExtractionExitsImmediatelyOnCancellation() async {
        let collector = DiagnosticCollector()
        let token = WeaveBoundaryDiagnostics.addObserver { collector.append($0) }
        defer { token.cancel() }

        let times = [
            CMTime(seconds: 1.0, preferredTimescale: 600),
            CMTime(seconds: 0.5, preferredTimescale: 600),
            CMTime.zero,
        ]

        let cancelCalls = OSAllocatedUnfairLock(initialState: 0)
        let cancelledResult = await ThumbnailService.extractFirstVideoFrame(candidateTimes: times) { _ in
            cancelCalls.withLock { $0 += 1 }
            throw CancellationError()
        }
        XCTAssertNil(cancelledResult)
        XCTAssertEqual(cancelCalls.withLock { $0 }, 1)
        XCTAssertTrue(collector.snapshot().isEmpty)

        let failureCalls = OSAllocatedUnfairLock(initialState: 0)
        let failedResult = await ThumbnailService.extractFirstVideoFrame(candidateTimes: times) { _ in
            failureCalls.withLock { $0 += 1 }
            throw NSError(domain: "Stage3BoundaryDiagnosticsTests", code: 99)
        }
        XCTAssertNil(failedResult)
        XCTAssertEqual(failureCalls.withLock { $0 }, 3)

        let events = collector.snapshot().filter { $0.domain == .thumbnail }
        XCTAssertEqual(events.count, 1)
        XCTAssertEqual(events.first?.operation, "video.generateFrame")
        XCTAssertEqual(events.first?.redactedSummary, "Stage3BoundaryDiagnosticsTests#99")
    }

    // MARK: - 7. Stage 3 Micro-Rework ReDoS & PEM Truncation Regressions

    func testLogRedactorHandlesShortMultilineTruncatedPEMWithoutFalsePositivesOnInlineText() {
        let pemBegin = "-----BEGIN " + "PRIVATE KEY-----"
        let pemRsaBegin = "-----BEGIN RSA " + "PRIVATE KEY-----"
        let pemTestBegin = "-----BEGIN " + "TEST-----"

        let shortMultiline = "Err: \(pemBegin)\nMIIEvQIBADAN\nnext"
        for output in [
            LogRedactor.redactUnbounded(shortMultiline),
            LogRedactor.redactBoundarySummary(shortMultiline),
            LogRedactor.redact(shortMultiline),
        ] {
            XCTAssertTrue(output.contains("<REDACTED_KEY>"), "Missing PEM redaction in: \(output)")
            XCTAssertTrue(output.contains("next"), "Trailing context must be preserved in: \(output)")
            XCTAssertFalse(output.contains("MIIEvQIBADAN"), "Leaked short multiline PEM body in: \(output)")
            XCTAssertFalse(output.contains("PRIVATE KEY"), "Leaked PEM header in: \(output)")
        }

        let headeredTruncatedBlank = "Err: \(pemRsaBegin)\nProc-Type: 4,ENCRYPTED\nDEK-Info: AES-128-CBC,1234\n\nMIIEvQIBADAN\nAQ==\nnext"
        let headeredTruncatedCompact = "Err: \(pemRsaBegin)\nProc-Type: 4,ENCRYPTED\nMIIEvQIBADAN\nnext"
        for headeredInput in [headeredTruncatedBlank, headeredTruncatedCompact] {
            for output in [
                LogRedactor.redactUnbounded(headeredInput),
                LogRedactor.redactBoundarySummary(headeredInput),
                LogRedactor.redact(headeredInput),
            ] {
                XCTAssertTrue(output.contains("<REDACTED_KEY>"), "Missing headered PEM redaction in: \(output)")
                XCTAssertTrue(output.contains("next"), "Trailing context must be preserved in: \(output)")
                for leaked in ["MIIEvQIBADAN", "Proc-Type", "DEK-Info", "AQ==", "PRIVATE KEY"] {
                    XCTAssertFalse(output.contains(leaked), "Leaked '\(leaked)' in: \(output)")
                }
            }
        }

        let inlineBenign = "\(pemTestBegin) hello"
        XCTAssertEqual(LogRedactor.redactUnbounded(inlineBenign), "<REDACTED_KEY> hello")
        XCTAssertEqual(LogRedactor.redactBoundarySummary(inlineBenign), "<REDACTED_KEY> hello")
        XCTAssertEqual(LogRedactor.redact(inlineBenign), "<REDACTED_KEY> hello")

        let safeSentence = "Timeout after 30 seconds (HTTP 504, retry 3/5) on 2026/12/07 read/write 587/587 HTTP/1.1"
        XCTAssertEqual(LogRedactor.redactUnbounded(safeSentence), safeSentence)
        XCTAssertEqual(LogRedactor.redactBoundarySummary(safeSentence), safeSentence)

        let extMention = "Export to .pdf format"
        XCTAssertEqual(LogRedactor.redactUnbounded(extMention), extMention)
        XCTAssertEqual(LogRedactor.redactBoundarySummary(extMention), extMention)

        XCTAssertEqual(LogRedactor.redactUnbounded("Failed to read report.pdf."), "Failed to read <REDACTED_FILE>.")
        XCTAssertEqual(LogRedactor.redactUnbounded("Failed to read archive.tar.gz"), "Failed to read <REDACTED_FILE>")
        XCTAssertEqual(LogRedactor.redactUnbounded("Contact alice.chen@corp.example."), "Contact <REDACTED_EMAIL>.")
        XCTAssertEqual(LogRedactor.redactUnbounded("Failed: docs/Q4 财务.pdf"), "Failed: <REDACTED_PATH>")
        XCTAssertEqual(LogRedactor.redactUnbounded("Failed: docs/2026/Q4 财务.pdf"), "Failed: <REDACTED_PATH>")

        let usersPrefix = "/" + "Users" + "/"
        XCTAssertEqual(LogRedactor.redactUnbounded("Missing \(usersPrefix)alice/.hidden/secret.env"), "Missing \(LogRedactor.redactedHomeToken)")

        let quotedRelative = "Failed: 'Secrets/Finance/plan'"
        for output in [LogRedactor.redactUnbounded(quotedRelative), LogRedactor.redactBoundarySummary(quotedRelative)] {
            for leaked in ["Secrets", "Finance", "plan"] {
                XCTAssertFalse(output.contains(leaked), "Leaked '\(leaked)' in: \(output)")
            }
        }
    }

    func testLogRedactorPreservesDiagnosticsAcrossMalformedPEMHeaderBoundaries() {
        let begin = "-----BEGIN " + "A-----"
        let end = "-----END " + "A-----"
        let secret = "MIIEvQIBADAN"
        let redactors: [(String) -> String] = [
            LogRedactor.redactUnbounded, LogRedactor.redactBoundarySummary, LogRedactor.redact,
        ]
        for valuePrefix in [" ", "z"] {
            for boundary in [begin, end] {
                for closing in ["", "\n" + end] {
                    // A header-looking diagnostic before another key must not become the
                    // previous key's header, even when its value has no separating space.
                    let input = "Err: \(begin)\nX:\(valuePrefix)\(boundary)\n" +
                        "Err: \(begin)\n\(secret)\(closing)\nnext"
                    for redact in redactors {
                        let output = redact(input)
                        XCTAssertEqual(output.components(separatedBy: "Err:").count, 3, output)
                        XCTAssertTrue(output.contains("next"), output)
                        XCTAssertTrue(output.contains("<REDACTED_KEY>"), output)
                        XCTAssertFalse(output.contains(secret), output)
                        XCTAssertFalse(output.contains("BEGIN A"), output)
                        XCTAssertFalse(output.contains("END A"), output)
                    }
                }
            }
        }
    }

    func testLogRedactorRepeatedPEMHeaderMarkersScaleLinearly() {
        let begin = "-----BEGIN " + "A-----"
        let secret = "MIIEvQIBADAN"
        let redactors: [(String, (String) -> String)] = [
            ("unbounded", LogRedactor.redactUnbounded),
            ("summary", LogRedactor.redactBoundarySummary),
            ("bounded", LogRedactor.redact),
        ]
        // Compile all lazily initialized PEM expressions outside the measured region.
        for (_, redact) in redactors {
            _ = redact("Err: \(begin)\n\(secret)\n-----END A-----\nnext")
            _ = redact("Err: \(begin)\n\(secret)\nnext")
        }
        for valuePrefix in [" ", "z"] {
            let line = "X:\(valuePrefix)\(begin)\n"
            XCTAssertEqual(line.utf8.count, 21)
            for (name, redact) in redactors {
                var previous = 0.0
                for count in [780, 1560, 3120] {
                    // Keep the diagnostic and actual secret before the attack so bounded
                    // outputs can also prove privacy and context retention after truncation.
                    let input = "Err: \(begin)\n\(secret)\nnext\n" + String(repeating: line, count: count)
                    var fastest = Double.infinity
                    for _ in 0..<3 {
                        // The redactor is synchronous. Measure its CPU work without runner preemption.
                        let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
                        let output = redact(input)
                        let end = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
                        guard start > 0, end > start else {
                            return XCTFail("Could not measure redactor thread CPU time")
                        }
                        let seconds = Double(end - start) / 1e9
                        fastest = min(fastest, seconds)
                        XCTAssertTrue(output.hasPrefix("Err: <REDACTED_KEY> next"))
                        XCTAssertFalse(output.contains(secret))
                        XCTAssertFalse(output.contains("BEGIN A"))
                    }
                    let label = "\(name), header=\(valuePrefix.debugDescription), attackBytes=\(count * line.utf8.count), seconds=\(fastest)"
                    // Preserve the absolute and growth budgets. Min-of-three plus
                    // 3 ms slack avoids treating small measurement differences as superlinear growth.
                    XCTAssertLessThan(fastest, 0.15 * Double(count) / 1560, label)
                    if previous > 0 {
                        XCTAssertLessThan(fastest, previous * 3 + 0.003, label)
                    }
                    previous = fastest
                }
            }
        }
    }

    func testLogRedactorResistsAdversarialReDoSPayloadsInLinearTime() {
        let usersPrefix = "/" + "Users" + "/"
        let pemKeyBegin = "-----BEGIN " + "KEY-----"
        let pemRsaKeyBegin = "-----BEGIN RSA " + "KEY-----"
        let pemRsaKeyEnd = "-----END RSA " + "KEY-----"

        // Warm up static NSRegularExpression compilation once before timing adversarial payloads.
        _ = LogRedactor.redactBoundarySummary(
            "\(pemKeyBegin)\nMIIEvQIBADAN\n \(usersPrefix)alice/a.pdf https://u:p@h?k=v#f 'a.pdf' ‘a.pdf’ \"a.pdf\" `x` 1234-5678-9012-3456"
        )

        let clock = ContinuousClock()
        let maxSeconds = 0.25

        func elapsedSeconds(since start: ContinuousClock.Instant) -> Double {
            let dur = clock.now - start
            return Double(dur.components.seconds) + Double(dur.components.attoseconds) / 1e18
        }

        func assertFast(
            _ label: String,
            input: String,
            verifyUnbounded: (String) -> Void,
            verifySummary: (String) -> Void
        ) {
            let t0 = clock.now
            let unbounded = LogRedactor.redactUnbounded(input)
            let unboundedSec = elapsedSeconds(since: t0)
            XCTAssertLessThan(unboundedSec, maxSeconds, "\(label) redactUnbounded exceeded budget: \(unboundedSec)s")
            verifyUnbounded(unbounded)

            let t1 = clock.now
            let summary = LogRedactor.redactBoundarySummary(input)
            let summarySec = elapsedSeconds(since: t1)
            XCTAssertLessThan(summarySec, maxSeconds, "\(label) redactBoundarySummary exceeded budget: \(summarySec)s")
            XCTAssertLessThanOrEqual(summary.count, LogRedactor.maxDiagnosticLength + 1)
            verifySummary(summary)

            let t2 = clock.now
            let bounded = LogRedactor.redact(input)
            let boundedSec = elapsedSeconds(since: t2)
            XCTAssertLessThan(boundedSec, maxSeconds, "\(label) redact exceeded budget: \(boundedSec)s")
            XCTAssertLessThanOrEqual(bounded.count, LogRedactor.maxDiagnosticLength + 1)
        }

        // S3R-P1-1: PEM header overlapping whitespace with missing Base64 body (k=200)
        assertFast(
            "S3R-P1-1a",
            input: pemKeyBegin + "\n" + String(repeating: "X:     1\n", count: 200),
            verifyUnbounded: {
                XCTAssertTrue($0.contains("<REDACTED_KEY>"))
                XCTAssertFalse($0.contains("BEGIN KEY"))
            },
            verifySummary: {
                XCTAssertTrue($0.contains("<REDACTED_KEY>"))
                XCTAssertFalse($0.contains("BEGIN KEY"))
            }
        )
        assertFast(
            "S3R-P1-1b",
            input: pemKeyBegin + "\n" + String(repeating: "Proc-Type: 4\n", count: 200),
            verifyUnbounded: {
                XCTAssertTrue($0.contains("<REDACTED_KEY>"))
                XCTAssertFalse($0.contains("BEGIN KEY"))
            },
            verifySummary: {
                XCTAssertTrue($0.contains("<REDACTED_KEY>"))
                XCTAssertFalse($0.contains("BEGIN KEY"))
            }
        )

        // S3R-P1-2: relativeMultiSegmentPathRegex lookbehind & common prefix backtracking
        let eq16k = String(repeating: "=", count: 16000)
        assertFast("S3R-P1-2a", input: eq16k, verifyUnbounded: { XCTAssertEqual($0, eq16k) }, verifySummary: { _ in })

        let eq16kSlash = eq16k + "/"
        assertFast("S3R-P1-2b", input: eq16kSlash, verifyUnbounded: { XCTAssertEqual($0, eq16kSlash) }, verifySummary: { _ in })

        let aposSlash = "'" + String(repeating: "a'b", count: 5400) + "/!"
        assertFast("S3R-P1-2c", input: aposSlash, verifyUnbounded: { XCTAssertEqual($0, aposSlash) }, verifySummary: { _ in })

        // S3R-P1-3: curly single-quote open/close & alternating quotes
        let curlyOpen5400 = String(repeating: "‘a ", count: 5400)
        assertFast(
            "S3R-P1-3a",
            input: curlyOpen5400,
            verifyUnbounded: { XCTAssertEqual($0, curlyOpen5400.trimmingCharacters(in: .whitespacesAndNewlines)) },
            verifySummary: { _ in }
        )

        let curlyClosed5400 = curlyOpen5400 + "’"
        assertFast(
            "S3R-P1-3b",
            input: curlyClosed5400,
            verifyUnbounded: { XCTAssertEqual($0, curlyClosed5400) },
            verifySummary: { _ in }
        )
        XCTAssertTrue(LogRedactor.redactBoundarySummary(String(repeating: "‘a ", count: 40) + "’").contains("‘<REDACTED>’"))

        let curlyAB3200 = String(repeating: "‘a’b ", count: 3200)
        assertFast(
            "S3R-P1-3c",
            input: curlyAB3200,
            verifyUnbounded: { XCTAssertEqual($0, curlyAB3200.trimmingCharacters(in: .whitespacesAndNewlines)) },
            verifySummary: { _ in }
        )

        // P2-Obs-1: Full-pipeline 16KB linear hardening with deliberate trigger characters
        assertFast(
            "P2-Obs-1a",
            input: usersPrefix + String(repeating: "a.", count: 8192) + "xyz",
            verifyUnbounded: { XCTAssertEqual($0, LogRedactor.redactedHomeToken) },
            verifySummary: { XCTAssertEqual($0, LogRedactor.redactedHomeToken) }
        )
        assertFast(
            "P2-Obs-1b",
            input: usersPrefix + String(repeating: "a.", count: 4096) + " @x",
            verifyUnbounded: { XCTAssertEqual($0, "\(LogRedactor.redactedHomeToken). @x") },
            verifySummary: { XCTAssertEqual($0, "\(LogRedactor.redactedHomeToken). @x") }
        )
        assertFast(
            "P2-Obs-1c",
            input: String(repeating: pemRsaKeyBegin + " ", count: 600) + pemRsaKeyEnd,
            verifyUnbounded: {
                XCTAssertTrue($0.contains("<REDACTED_KEY>"))
                XCTAssertFalse($0.contains("RSA KEY"))
            },
            verifySummary: {
                XCTAssertTrue($0.contains("<REDACTED_KEY>"))
                XCTAssertFalse($0.contains("RSA KEY"))
            }
        )
        assertFast(
            "P2-Obs-1d",
            input: String(repeating: "“" + usersPrefix, count: 1000) + "”",
            verifyUnbounded: { XCTAssertEqual($0, "“<REDACTED>”") },
            verifySummary: { XCTAssertEqual($0, "“<REDACTED>”") }
        )
        assertFast(
            "P2-Obs-1e",
            input: String(repeating: "https://", count: 2000) + "a?k=v#frag",
            verifyUnbounded: {
                XCTAssertTrue($0.contains(LogRedactor.redactedQueryToken))
                XCTAssertFalse($0.contains("k=v"))
                XCTAssertFalse($0.contains("frag"))
            },
            verifySummary: {
                XCTAssertFalse($0.contains("k=v"))
                XCTAssertFalse($0.contains("frag"))
            }
        )
        assertFast(
            "P2-Obs-1f",
            input: String(repeating: "https://", count: 2000) + "a ?k=v #frag",
            verifyUnbounded: {
                XCTAssertTrue($0.contains(LogRedactor.redactedQueryToken))
                XCTAssertFalse($0.contains("k=v"))
            },
            verifySummary: {
                XCTAssertFalse($0.contains("k=v"))
            }
        )
        assertFast(
            "P2-Obs-1g",
            input: String(repeating: "a.", count: 4096) + "@example.com",
            verifyUnbounded: { XCTAssertEqual($0, LogRedactor.redactedEmailToken) },
            verifySummary: { XCTAssertEqual($0, LogRedactor.redactedEmailToken) }
        )

        let emailSpaceAt = String(repeating: "a.", count: 4096) + " @x.com"
        assertFast(
            "P2-Obs-1h",
            input: emailSpaceAt,
            verifyUnbounded: { XCTAssertEqual($0, emailSpaceAt) },
            verifySummary: { _ in }
        )

        let straightSingleClosed = String(repeating: "'a ", count: 5400) + "'"
        assertFast(
            "P2-Obs-1i",
            input: straightSingleClosed,
            verifyUnbounded: { XCTAssertEqual($0, straightSingleClosed) },
            verifySummary: { _ in }
        )
        XCTAssertTrue(LogRedactor.redactBoundarySummary(String(repeating: "'a ", count: 40) + "'").contains("'<REDACTED>'"))
    }
}
