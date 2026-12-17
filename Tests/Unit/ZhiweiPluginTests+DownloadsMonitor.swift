import Darwin
import Foundation
import XCTest
@testable import WeavePluginKit
@testable import WeaveZhiweiPlugin

extension ZhiweiPluginTests {
    // MARK: - Downloads Monitor False-Positive Suppression & Provenance

    func testDownloadParserQuarantineAndProgressFiltering() {
        let now = Date(timeIntervalSince1970: 1_760_000_000)
        let freshHex = String(Int64(now.timeIntervalSince1970) - 4, radix: 16)
        let staleHex = String(Int64(now.timeIntervalSince1970) - 180, radix: 16)

        let chromeInfo = ZhiweiDownloadParser.parseQuarantineAttribute("0081;\(freshHex);Google Chrome;11111111-2222-3333-4444-555555555555")
        XCTAssertEqual(chromeInfo?.agentName, "Google Chrome")
        XCTAssertEqual(chromeInfo?.uuid, "11111111-2222-3333-4444-555555555555")
        XCTAssertEqual(chromeInfo?.dedupToken, "uuid:11111111-2222-3333-4444-555555555555")
        XCTAssertTrue(chromeInfo.map { ZhiweiDownloadParser.isFreshDownloadQuarantine($0, now: now) } == true)
        XCTAssertEqual(ZhiweiDownloadParser.normalizeQuarantineAgentLabel("Google Chrome"), "Chrome")
        XCTAssertEqual(ZhiweiDownloadParser.normalizeQuarantineAgentLabel("ego lite"), "ego lite")

        let staleInfo = ZhiweiDownloadParser.parseQuarantineAttribute("0081;\(staleHex);Safari;AAAA-BBBB")
        XCTAssertNotNil(staleInfo)
        XCTAssertFalse(staleInfo.map { ZhiweiDownloadParser.isFreshDownloadQuarantine($0, now: now) } == true)

        for localTool in ["Archive Utility", "归档实用工具", "BOMArchiveHelper", "The Unarchiver", "Keka", "Finder", "访达", "ditto", "unzip"] {
            XCTAssertTrue(ZhiweiDownloadParser.isLocalArchiveOrFileToolAgent(localTool), "Should classify \(localTool) as local tool")
            XCTAssertNil(ZhiweiDownloadParser.normalizeQuarantineAgentLabel(localTool))
            let toolInfo = ZhiweiDownloadParser.parseQuarantineAttribute("0081;\(freshHex);\(localTool);CCCC-DDDD")
            XCTAssertFalse(toolInfo.map { ZhiweiDownloadParser.isFreshDownloadQuarantine($0, now: now) } == true)
        }

        XCTAssertNil(ZhiweiDownloadParser.parseQuarantineAttribute("malformed"))
        XCTAssertNil(ZhiweiDownloadParser.parseQuarantineAttribute("0081;zzzz;Safari;"))

        let pdfURL = URL(fileURLWithPath: "/tmp/Report.pdf")
        let partialURL = URL(fileURLWithPath: "/tmp/Report.pdf.crdownload")
        XCTAssertTrue(ZhiweiDownloadParser.shouldTrackProgressOperation(kind: .downloading, fileURL: pdfURL))
        XCTAssertTrue(ZhiweiDownloadParser.shouldTrackProgressOperation(kind: .receiving, fileURL: pdfURL))
        XCTAssertTrue(ZhiweiDownloadParser.shouldTrackProgressOperation(kind: nil, fileURL: partialURL))
        XCTAssertFalse(ZhiweiDownloadParser.shouldTrackProgressOperation(kind: .copying, fileURL: pdfURL))
        XCTAssertFalse(ZhiweiDownloadParser.shouldTrackProgressOperation(kind: .duplicating, fileURL: pdfURL))
        XCTAssertFalse(ZhiweiDownloadParser.shouldTrackProgressOperation(kind: .decompressingAfterDownloading, fileURL: pdfURL))
        XCTAssertFalse(ZhiweiDownloadParser.shouldTrackProgressOperation(kind: nil, fileURL: pdfURL))
    }

    func testLiveDownloadsMonitorIgnoresLocalFileOperationsInDownloads() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("weavepivot-zhiwei-local-ops-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let existingFile = tempDir.appendingPathComponent("OriginalReport.pdf")
        try Data(repeating: 0x22, count: 4096).write(to: existingFile)

        final class EventCollector: @unchecked Sendable {
            let lock = NSLock()
            var activeNames: [String] = []
            var completions: [ZhiweiDownloadEntry] = []
        }
        let collector = EventCollector()

        let monitor = LiveDownloadsMonitorProvider(downloadsURL: tempDir)
        monitor.startObserving { entries, newlyCompleted in
            collector.lock.withLock {
                collector.activeNames.append(contentsOf: entries.filter { !$0.isCompleted }.map(\.fileName))
                if let newlyCompleted {
                    collector.completions.append(newlyCompleted)
                }
            }
        }
        defer { monitor.stopObserving() }

        // Allow initial baseline scan to settle.
        try await Task.sleep(for: .milliseconds(80))

        // 1. Same-directory rename (inode preserved)
        let renamedFile = tempDir.appendingPathComponent("RenamedReport.pdf")
        try FileManager.default.moveItem(at: existingFile, to: renamedFile)

        // 2. Create and rename an ordinary folder (Cmd+Shift+N / folder organization)
        let newFolder = tempDir.appendingPathComponent("Untitled Folder")
        try FileManager.default.createDirectory(at: newFolder, withIntermediateDirectories: true)
        let renamedFolder = tempDir.appendingPathComponent("ProjectDocs")
        try FileManager.default.moveItem(at: newFolder, to: renamedFolder)

        // 3. Create / copy a plain local file without quarantine or partial suffix
        let localCopy = tempDir.appendingPathComponent("LocalDraft.md")
        try Data("# Local notes\n".utf8).write(to: localCopy)

        // 4. Move/restore a file carrying a STALE (>30s old) quarantine attribute
        let restoredFile = tempDir.appendingPathComponent("RestoredFromTrash.dmg")
        try Data(repeating: 0x33, count: 8192).write(to: restoredFile)
        let staleEpochHex = String(Int64(Date().timeIntervalSince1970) - 3600, radix: 16)
        Self.setQuarantineAttribute("0081;\(staleEpochHex);Google Chrome;\(UUID().uuidString)", at: restoredFile)

        // 5. Extract a file stamped with fresh quarantine by Archive Utility / Keka
        let unzippedFile = tempDir.appendingPathComponent("ExtractedDesign.sketch")
        try Data(repeating: 0x44, count: 8192).write(to: unzippedFile)
        let freshEpochHex = String(Int64(Date().timeIntervalSince1970), radix: 16)
        Self.setQuarantineAttribute("0081;\(freshEpochHex);Archive Utility;\(UUID().uuidString)", at: unzippedFile)

        // 6. Finder `.copying` NSProgress in Downloads must be ignored
        let copyProgress = Progress(totalUnitCount: 10_000_000)
        copyProgress.kind = .file
        copyProgress.fileOperationKind = .copying
        copyProgress.fileURL = tempDir.appendingPathComponent("CopiedVideo.mov")
        copyProgress.completedUnitCount = 5_000_000
        copyProgress.publish()
        try await Task.sleep(for: .milliseconds(120))
        copyProgress.unpublish()

        try await Task.sleep(for: .milliseconds(250))

        let (activeNames, completions) = collector.lock.withLock { (collector.activeNames, collector.completions) }
        XCTAssertTrue(activeNames.isEmpty, "Local Finder copying must not appear as active download: \(activeNames)")
        XCTAssertTrue(completions.isEmpty, "Local file operations in Downloads must not trigger download notifications: \(completions.map(\.fileName))")
    }

    func testLiveDownloadsMonitorDetectsFreshQuarantineAndSuppressesDuplicateUUID() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("weavepivot-zhiwei-quarantine-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        final class CompletionCollector: @unchecked Sendable {
            let lock = NSLock()
            var completions: [ZhiweiDownloadEntry] = []
        }
        let collector = CompletionCollector()

        let monitor = LiveDownloadsMonitorProvider(downloadsURL: tempDir)
        monitor.startObserving { _, newlyCompleted in
            if let newlyCompleted {
                collector.lock.withLock { collector.completions.append(newlyCompleted) }
            }
        }
        defer { monitor.stopObserving() }
        try await Task.sleep(for: .milliseconds(80))

        // 1. Instant <50ms browser download carrying fresh com.apple.quarantine (no partial file seen)
        let sharedUUID = UUID().uuidString
        let epochHex = String(Int64(Date().timeIntervalSince1970), radix: 16)
        let quarantineValue = "0081;\(epochHex);ego lite;\(sharedUUID)"

        // Write outside tempDir first, stamp quarantine, then move in atomically (mirrors real browser finalization).
        let stagingDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("weavepivot-zhiwei-stage-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: stagingDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: stagingDir) }

        let stagedFile = stagingDir.appendingPathComponent("ReleaseAsset.png")
        try Data(repeating: 0x55, count: 4096).write(to: stagedFile)
        Self.setQuarantineAttribute(quarantineValue, at: stagedFile)
        let finalFile = tempDir.appendingPathComponent("ReleaseAsset.png")
        try FileManager.default.moveItem(at: stagedFile, to: finalFile)

        for _ in 0..<25 {
            if collector.lock.withLock({ !collector.completions.isEmpty }) { break }
            try await Task.sleep(for: .milliseconds(40))
        }
        let firstBatch = collector.lock.withLock { collector.completions }
        XCTAssertEqual(firstBatch.count, 1)
        XCTAssertEqual(firstBatch.first?.fileName, "ReleaseAsset.png")
        XCTAssertEqual(firstBatch.first?.browserLabel, "ego lite")

        // 2. Cmd+D duplicate in Downloads inherits the exact same quarantine UUID -> must NOT re-trigger.
        let stagedDup = stagingDir.appendingPathComponent("ReleaseAsset copy.png")
        try Data(repeating: 0x55, count: 4096).write(to: stagedDup)
        Self.setQuarantineAttribute(quarantineValue, at: stagedDup)
        let duplicateFile = tempDir.appendingPathComponent("ReleaseAsset copy.png")
        try FileManager.default.moveItem(at: stagedDup, to: duplicateFile)

        try await Task.sleep(for: .milliseconds(250))
        let afterDuplicate = collector.lock.withLock { collector.completions }
        XCTAssertEqual(afterDuplicate.count, 1, "Duplicating a freshly downloaded file with the same quarantine UUID must stay silent")
    }

    func testLiveDownloadsMonitorDetectsAirDropProgressHandoffCompletion() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("weavepivot-zhiwei-airdrop-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        final class Collector: @unchecked Sendable {
            let lock = NSLock()
            var sawActiveAirDrop = false
            var completed: ZhiweiDownloadEntry?
        }
        let collector = Collector()

        let monitor = LiveDownloadsMonitorProvider(downloadsURL: tempDir)
        monitor.startObserving { entries, newlyCompleted in
            collector.lock.withLock {
                if entries.contains(where: { !$0.isCompleted && $0.browserLabel == "AirDrop" }) {
                    collector.sawActiveAirDrop = true
                }
                if let newlyCompleted {
                    collector.completed = newlyCompleted
                }
            }
        }
        defer { monitor.stopObserving() }
        try await Task.sleep(for: .milliseconds(80))

        let targetURL = tempDir.appendingPathComponent("PhotoFromPhone.heic")
        let progress = Progress(totalUnitCount: 2_000_000)
        progress.kind = .file
        progress.fileOperationKind = .receiving
        progress.fileURL = targetURL
        progress.completedUnitCount = 1_000_000
        progress.publish()

        for _ in 0..<25 {
            if collector.lock.withLock({ collector.sawActiveAirDrop }) { break }
            try await Task.sleep(for: .milliseconds(30))
        }
        XCTAssertTrue(collector.lock.withLock { collector.sawActiveAirDrop }, "AirDrop .receiving NSProgress should surface as active")

        // File is written on disk before progress unpublishes (tests activeProgressTargetNames exclusion).
        try Data(repeating: 0x77, count: 16_384).write(to: targetURL)
        try await Task.sleep(for: .milliseconds(120))
        progress.completedUnitCount = 2_000_000
        progress.unpublish()

        for _ in 0..<25 {
            if collector.lock.withLock({ collector.completed != nil }) { break }
            try await Task.sleep(for: .milliseconds(40))
        }
        let finished = collector.lock.withLock { collector.completed }
        XCTAssertEqual(finished?.fileName, "PhotoFromPhone.heic")
        XCTAssertEqual(finished?.browserLabel, "AirDrop")
        XCTAssertEqual(finished?.isCompleted, true)
    }

    func testLiveDownloadsMonitorMatchesConcurrentChromiumPartialsByInode() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("weavepivot-zhiwei-inode-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        final class Collector: @unchecked Sendable {
            let lock = NSLock()
            var activeCount = 0
            var completed: ZhiweiDownloadEntry?
        }
        let collector = Collector()

        let monitor = LiveDownloadsMonitorProvider(downloadsURL: tempDir)
        monitor.startObserving { entries, newlyCompleted in
            collector.lock.withLock {
                collector.activeCount = entries.filter { !$0.isCompleted }.count
                if let newlyCompleted {
                    collector.completed = newlyCompleted
                }
            }
        }
        defer { monitor.stopObserving() }
        try await Task.sleep(for: .milliseconds(80))

        let p1 = tempDir.appendingPathComponent("Unconfirmed 1001.crdownload")
        let p2 = tempDir.appendingPathComponent("Unconfirmed 1002.crdownload")
        try Data(repeating: 0x11, count: 32_768).write(to: p1)
        try Data(repeating: 0x22, count: 32_768).write(to: p2)

        for _ in 0..<25 {
            if collector.lock.withLock({ collector.activeCount == 2 }) { break }
            try await Task.sleep(for: .milliseconds(40))
        }
        XCTAssertEqual(collector.lock.withLock { collector.activeCount }, 2)

        // Complete only the first partial via atomic rename while second remains in progress.
        let final1 = tempDir.appendingPathComponent("AlphaSpec.pdf")
        try FileManager.default.moveItem(at: p1, to: final1)

        for _ in 0..<25 {
            if collector.lock.withLock({ collector.completed != nil }) { break }
            try await Task.sleep(for: .milliseconds(40))
        }
        let finished = collector.lock.withLock { collector.completed }
        XCTAssertEqual(finished?.fileName, "AlphaSpec.pdf")
        XCTAssertEqual(finished?.browserLabel, "Chromium")
        XCTAssertEqual(collector.lock.withLock { collector.activeCount }, 1)
    }

    private static func setQuarantineAttribute(_ value: String, at url: URL) {
        let bytes = Array(value.utf8)
        let rc = bytes.withUnsafeBytes { raw in
            Darwin.setxattr(url.path, "com.apple.quarantine", raw.baseAddress, raw.count, 0, 0)
        }
        XCTAssertEqual(rc, 0, "setxattr com.apple.quarantine should succeed in temp directory")
    }
}
