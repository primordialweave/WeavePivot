import AppKit
import CoreGraphics
import Foundation
import SQLite3
import XCTest
@testable import WeavePluginKit
@testable import WeaveKernelCore
@testable import WeaveServices
@testable import WeaveClipboardPlugin

final class M8V10ReleaseReadinessTests: XCTestCase {
    private func makeTempDirectory() throws -> URL {
        let base = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("weavepivot-m8-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(
            at: base,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        return base
    }

    private func makePNGBytes(width: Int = 80, height: Int = 60) throws -> Data {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        ctx.setFillColor(CGColor(red: 0.404, green: 0.816, blue: 0.694, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return try SystemScreenCaptureBroker.encodePNG(from: ctx.makeImage()!)
    }

    func testLargeLibrary1200ItemsSearchAndSummaryPerformance() async throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let dbURL = dir.appendingPathComponent("Database/weavepivot.sqlite")
        let blobStore = try ManagedBlobStore(mode: .memoryOnly)
        let repo = try SQLiteAssetRepository(mode: .persistent(databaseURL: dbURL), blobStore: blobStore)

        let baseTime = Date(timeIntervalSince1970: 1_750_000_000)
        for idx in 0..<1_200 {
            let isTargetASCII = idx == 42 || idx == 999
            let isTargetCJK = idx == 123
            let kind: AssetKind = switch idx % 3 {
            case 0: .text
            case 1: .link
            default: .file
            }
            let textBody: String = if isTargetASCII {
                "SwiftConcurrencyToken sample snippet #\(idx)"
            } else if isTargetCJK {
                "织枢青玉液态玻璃原生笔记 #\(idx)"
            } else {
                "Synthetic clipboard entry #\(idx) payload block"
            }

            let asset = WeaveAsset(
                kind: kind,
                scopes: [.clipboardHistory],
                payloadLocation: .inlineText(textBody),
                contentFingerprint: "m8-bulk-\(idx)",
                isPinned: idx < 25,
                byteCount: Int64(textBody.utf8.count),
                createdAt: baseTime.addingTimeInterval(Double(idx)),
                updatedAt: baseTime.addingTimeInterval(Double(idx))
            )
            _ = try await repo.upsert(asset, title: textBody, searchText: textBody)
        }

        let summary = try await repo.summaryCounts(scope: .clipboardHistory)
        XCTAssertEqual(summary.totalCount, 1_200)
        XCTAssertEqual(summary.pinnedCount, 25)
        XCTAssertEqual(summary.countsByKind[.text], 400)
        XCTAssertEqual(summary.countsByKind[.link], 400)
        XCTAssertEqual(summary.countsByKind[.file], 400)

        let asciiStart = ProcessInfo.processInfo.systemUptime
        let asciiHits = try await repo.query(AssetQuery(scope: .clipboardHistory, searchText: "SwiftConcurrencyToken"))
        let asciiElapsed = ProcessInfo.processInfo.systemUptime - asciiStart
        XCTAssertEqual(asciiHits.count, 2)
        XCTAssertLessThan(asciiElapsed, 0.25)

        let cjkStart = ProcessInfo.processInfo.systemUptime
        let cjkHits = try await repo.query(AssetQuery(scope: .clipboardHistory, searchText: "青玉液态玻璃"))
        let cjkElapsed = ProcessInfo.processInfo.systemUptime - cjkStart
        XCTAssertEqual(cjkHits.count, 1)
        XCTAssertLessThan(cjkElapsed, 0.25)
    }

    func testSQLiteSchemaVersionAndCorruptFTSIndexSelfHeal() async throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let dbURL = dir.appendingPathComponent("Database/weavepivot.sqlite")
        let blobStore = try ManagedBlobStore(mode: .memoryOnly)
        var repo: SQLiteAssetRepository? = try SQLiteAssetRepository(mode: .persistent(databaseURL: dbURL), blobStore: blobStore)

        let schema = try await repo!.schemaVersion()
        XCTAssertEqual(schema, SQLiteAssetRepository.currentSchemaVersion)

        let asset = WeaveAsset(
            kind: .text,
            scopes: [.deskResident],
            payloadLocation: .inlineText("SelfHealVerificationToken"),
            contentFingerprint: "m8-heal-1"
        )
        _ = try await repo!.upsert(asset, title: "SelfHealVerificationToken", searchText: "SelfHealVerificationToken")
        await repo!.close()
        repo = nil

        // Simulate abrupt FTS5 index loss via raw sqlite3 handle.
        var rawDB: OpaquePointer?
        XCTAssertEqual(sqlite3_open(dbURL.path, &rawDB), SQLITE_OK)
        XCTAssertEqual(sqlite3_exec(rawDB, "DELETE FROM assets_fts;", nil, nil, nil), SQLITE_OK)
        sqlite3_close_v2(rawDB)

        let reopened = try SQLiteAssetRepository(mode: .persistent(databaseURL: dbURL), blobStore: blobStore)
        let beforeHeal = try await reopened.query(AssetQuery(scope: .deskResident, searchText: "SelfHealVerificationToken"))
        XCTAssertTrue(beforeHeal.isEmpty)

        let didHeal = try await reopened.verifyAndHealIndex()
        XCTAssertTrue(didHeal)
        let secondCheck = try await reopened.verifyAndHealIndex()
        XCTAssertFalse(secondCheck)

        let afterHeal = try await reopened.query(AssetQuery(scope: .deskResident, searchText: "SelfHealVerificationToken"))
        XCTAssertEqual(afterHeal.count, 1)
    }

    @MainActor
    func testAtomicThumbnailPurgeAndColdStartOrphanReconciliation() async throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let blobsDir = dir.appendingPathComponent("ManagedBlobs", isDirectory: true)
        let thumbsDir = dir.appendingPathComponent("Thumbnails", isDirectory: true)
        let dbURL = dir.appendingPathComponent("Database/weavepivot.sqlite")

        let blobStore = try ManagedBlobStore(mode: .persistent(rootURL: blobsDir))
        let repo = try SQLiteAssetRepository(mode: .persistent(databaseURL: dbURL), blobStore: blobStore)
        let thumbService = ThumbnailService(mode: .persistent(cacheDirectory: thumbsDir))
        let board = NSPasteboard(name: NSPasteboard.Name("com.willxue.pw.weavepivot.m8.\(UUID().uuidString)"))
        let clipStore = ClipboardStore(repository: repo, broker: PasteboardBroker(board: board), thumbnailService: thumbService)

        // External user file that must NEVER be touched.
        let externalFile = dir.appendingPathComponent("user-original.txt")
        try Data("KEEP ORIGINAL SAFE".utf8).write(to: externalFile)
        _ = try await repo.upsert(WeaveAsset(
            kind: .file,
            scopes: [.deskResident],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: externalFile.path),
            contentFingerprint: "m8-ext-1"
        ))

        let pngData = try makePNGBytes()
        let clipBlobID = UUID()
        _ = try await repo.storeManagedBlob(id: clipBlobID, data: pngData, fileExtension: "png")
        let clipImg = try await repo.upsert(WeaveAsset(
            kind: .image,
            scopes: [.clipboardHistory],
            payloadLocation: .managedBlob(blobID: clipBlobID, fileExtension: "png"),
            contentFingerprint: "m8-clip-img",
            byteCount: Int64(pngData.count)
        ))

        let deskBlobID = UUID()
        _ = try await repo.storeManagedBlob(id: deskBlobID, data: pngData, fileExtension: "png")
        let deskImg = try await repo.upsert(WeaveAsset(
            kind: .image,
            scopes: [.deskResident],
            payloadLocation: .managedBlob(blobID: deskBlobID, fileExtension: "png"),
            contentFingerprint: "m8-desk-img",
            byteCount: Int64(pngData.count)
        ))

        let clipThumb = await thumbService.thumbnailData(for: clipImg, repository: repo)
        let deskThumb = await thumbService.thumbnailData(for: deskImg, repository: repo)
        XCTAssertNotNil(clipThumb)
        XCTAssertNotNil(deskThumb)

        // Plant orphan disk thumbnail.
        let orphanThumbURL = thumbsDir.appendingPathComponent("deadbeef-orphan.png")
        try Data([0x89, 0x50, 0x4E, 0x47]).write(to: orphanThumbURL)

        // Clearing clipboard history cleans clipboard-only thumbnails + orphans while keeping Desk thumbnails & user file.
        await clipStore.clearClipboardHistory()
        let cachedRemaining = await thumbService.cachedCount()
        XCTAssertEqual(cachedRemaining, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: orphanThumbURL.path))
        let diskFiles = try FileManager.default.contentsOfDirectory(atPath: thumbsDir.path)
        XCTAssertEqual(diskFiles.count, 1)
        let preservedUserContent = try String(contentsOf: externalFile, encoding: .utf8)
        XCTAssertEqual(preservedUserContent, "KEEP ORIGINAL SAFE")
    }

    @MainActor
    func testVoiceOverAnnouncerThrottlingAndRedactedDiagnostics() {
        @MainActor
        final class StateBox {
            var delivered: [String] = []
            var voiceOverOn = true
        }
        let state = StateBox()
        let announcer = VoiceOverAnnouncer(
            minimumInterval: 1.2,
            isVoiceOverEnabled: { state.voiceOverOn },
            sink: { state.delivered.append($0) }
        )

        XCTAssertTrue(announcer.announce("First notice", nowUptime: 10.0))
        XCTAssertFalse(announcer.announce("Burst suppressed", nowUptime: 10.5))
        XCTAssertTrue(announcer.announce("After cooldown", nowUptime: 11.3))
        state.voiceOverOn = false
        XCTAssertFalse(announcer.announce("VoiceOver off", nowUptime: 20.0))
        XCTAssertEqual(state.delivered, ["First notice", "After cooldown"])

        let syntheticUserPrefix = "/" + "Users" + "/alice"
        let json = DiagnosticReportBuilder.buildJSON(DiagnosticSnapshot(
            appVersion: "1.0.0",
            osVersion: "macOS 27.2.1 (\(syntheticUserPrefix)/private/path)",
            storageMode: "persistent",
            schemaVersion: 1,
            activePluginIDs: ["builtin.flow", "builtin.desk"],
            clipboardItemCount: 12,
            deskItemCount: 4,
            customWorkflowCount: 3,
            mistShieldEnabled: true
        ))
        XCTAssertTrue(json.contains("\"appVersion\" : \"1.0.0\""))
        XCTAssertTrue(json.contains("\"schemaVersion\" : 1"))
        XCTAssertFalse(json.contains(syntheticUserPrefix))
        XCTAssertTrue(json.contains(LogRedactor.redactedHomeToken))
    }

    @MainActor
    func testAboutDiagnosticsCopyUsesBundleVersionAndSuppressesSelfCapture() async throws {
        let root = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let bundleURL = root.appendingPathComponent("TestApp.app", isDirectory: true)
        let contents = bundleURL.appendingPathComponent("Contents", isDirectory: true)
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        let plist = try PropertyListSerialization.data(
            fromPropertyList: [
                "CFBundleIdentifier": "com.example.weavepivot.about-test",
                "CFBundleShortVersionString": "2.3.4",
                "CFBundleVersion": "567",
                "LSMinimumSystemVersion": "26.1"
            ],
            format: .xml,
            options: 0
        )
        try plist.write(to: contents.appendingPathComponent("Info.plist"))
        let appBuildInfo = AppBuildInfo(bundle: try XCTUnwrap(Bundle(url: bundleURL)))
        XCTAssertEqual(appBuildInfo.version, "2.3.4")
        XCTAssertEqual(appBuildInfo.buildNumber, "567")
        XCTAssertEqual(appBuildInfo.minimumSystemVersion, "26.1")

        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let controller = ApplicationController(automated: true, appBuildInfo: appBuildInfo)
        controller.clipboardStore = try ClipboardStore.makeDefault(
            memoryOnly: true,
            allowPersistentUpgrade: false,
            board: board
        )

        await controller.copyRedactedDiagnostics()

        let copied = try XCTUnwrap(board.string(forType: .string))
        let snapshot = try JSONDecoder().decode(DiagnosticSnapshot.self, from: Data(copied.utf8))
        XCTAssertEqual(snapshot.appVersion, "2.3.4")
        XCTAssertEqual(snapshot.storageMode, "memoryOnly")
        XCTAssertTrue(controller.clipboardStore.broker.pollOnce().isEmpty)
        XCTAssertFalse(controller.isCopyingDiagnostics)
    }
}
