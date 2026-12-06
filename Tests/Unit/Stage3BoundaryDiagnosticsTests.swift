import CoreGraphics
import Foundation
import os
import SQLite3
import XCTest
#if canImport(WeavePluginKit)
@testable import WeavePluginKit
#endif
#if canImport(WeaveKernelCore)
@testable import WeaveKernelCore
#endif
#if canImport(WeaveServices)
@testable import WeaveServices
#endif
#if canImport(WeaveFlowEngine)
@testable import WeaveFlowEngine
#endif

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
}
