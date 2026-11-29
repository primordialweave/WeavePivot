import AppKit
import CryptoKit
import Foundation
import SwiftUI
import WeavePivot

@main struct Supplement {
    @MainActor static func main() {
        Task { @MainActor in
            do {
                try await exercise()
                exit(0)
            } catch {
                print("Driver error \(error)")
                exit(1)
            }
        }
        RunLoop.main.run()
    }

    @MainActor static func waitUntil(_ predicate: @escaping @MainActor () -> Bool, timeout: TimeInterval = 5) async -> Bool {
        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        while !predicate() && ProcessInfo.processInfo.systemUptime < deadline {
            try? await Task.sleep(for: .milliseconds(50))
        }
        return predicate()
    }

    @MainActor static func exercise() async throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let watchDir = root.appending(path: "watched")
        try FileManager.default.createDirectory(at: watchDir, withIntermediateDirectories: false)
        let name = NSPasteboard.Name("com.weavepivot.manualtests.supplement.\(UUID().uuidString)")
        let board = NSPasteboard(name: name)
        defer { board.releaseGlobally() }
        let broker = PasteboardBroker(board: board, frontmostBundleIDProvider: { "test.fixture.supplier" })
        let blobs = try ManagedBlobStore(mode: .memoryOnly)
        let repository = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobs)
        let store = ClipboardStore(
            repository: repository, broker: broker, ocrService: nil,
            quickLookController: ClipboardQuickLookController(stagingDirectory: root.appending(path: "quicklook"))
        )
        var records = [[String: Any]]()
        func record(_ test: String, _ check: String, _ pass: Bool, _ evidence: [String: Any]) {
            records.append(["case": test, "step": check, "pass": pass, "observed": evidence])
        }

        let asset = WeaveAsset(kind: .text, scopes: [.clipboardHistory], payloadLocation: .inlineText("织枢剪贴板"), contentFingerprint: "fixture-title")
        for query in ["织枢", "zs", "zhishu"] {
            let matched = ClipboardAdvancedMatcher.matches(asset: asset, query: query, mode: .standard, mistEnabled: false)
            let title = ClipboardSearchHighlighter.attributedText(asset.preferredDisplayTitle, query: query, mode: .standard, mistEnabled: false)
            let runs = title.runs.filter { $0.backgroundColor != nil }.count
            record("MT-13", "highlight_\(query)", matched && runs > 0, ["matched": matched, "coloredRuns": runs])
        }

        var callbacks = [String]()
        var ingestedIDs = [UUID]()
        let watcher = SystemScreenshotWatcher()
        let started = watcher.start(directory: watchDir) { url in
            callbacks.append(url.lastPathComponent)
            Task { @MainActor in
                if let saved = await store.ingestScreenshotFile(url) {
                    ingestedIDs.append(saved.id)
                }
            }
        }
        let context = CGContext(data: nil, width: 12, height: 8, bitsPerComponent: 8, bytesPerRow: 48, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(gray: 0.6, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 12, height: 8))
        let png = NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
        let first = watchDir.appending(path: "Screenshot 2026-11-28 at 10.00.00.png")
        let second = watchDir.appending(path: "截屏 2026-11-28 10.00.01.png")
        try png.write(to: first, options: .atomic)
        let arrived = await waitUntil({ ingestedIDs.count == 1 })
        try png.write(to: second, options: .atomic)
        let dedupArrived = await waitUntil({ ingestedIDs.count == 2 })
        try Data("ordinary non-screenshot".utf8).write(to: watchDir.appending(path: "notes.txt"))
        try await Task.sleep(for: .milliseconds(500))
        let clipRows = try await repository.query(AssetQuery(scope: .clipboardHistory))
        let deskRows = try await repository.query(AssetQuery(scope: .deskResident))
        let expectedDigest = SHA256.hash(data: png)
        let originalsMatch = try [first, second].allSatisfy { SHA256.hash(data: try Data(contentsOf: $0)) == expectedDigest }
        record("MT-25", "watch_events_and_deduplicate", started && arrived && dedupArrived && callbacks.count == 2 && Set(ingestedIDs).count == 1 && clipRows.count == 1 && clipRows.first?.id == deskRows.first?.id && deskRows.count == 1 && originalsMatch, [
            "callbacks": callbacks.count, "uniqueAssetIDs": Set(ingestedIDs).count, "historyRows": clipRows.count, "deskRows": deskRows.count, "bothOriginalSHA256Match": originalsMatch
        ])
        watcher.stop()
        let third = watchDir.appending(path: "Screenshot 2026-11-28 at 10.00.02.png")
        try png.write(to: third, options: .atomic)
        try await Task.sleep(for: .seconds(1))
        let thirdMatches = try SHA256.hash(data: Data(contentsOf: third)) == expectedDigest
        record("MT-25", "after_stop", !watcher.isWatching && callbacks.count == 2 && thirdMatches, ["watching": watcher.isWatching, " callbacksAfterStop": callbacks.count - 2, "thirdOriginalSHA256Matches": thirdMatches])

        let peer = NSPasteboard(name: name)
        var wingLabel = ""
        store.onQueueWingClaimChanged = { wingLabel = $0?.label ?? "" }
        store.startMonitoring()
        store.setPasteQueueActive(true)
        let texts = ["第一项", "第二项", "第三项"]
        @MainActor func fill() async -> Bool {
            for (index, text) in texts.enumerated() {
                peer.clearContents()
                guard peer.setString(text, forType: .string) else { return false }
                guard await waitUntil({ store.pasteQueue.count == index + 1 }) else { return false }
            }
            return true
        }
        @MainActor func consume() async -> [String] {
            var output = [String]()
            for _ in 0..<3 {
                _ = await store.popAndPasteNextFromQueue(yieldFocus: false)
                output.append(peer.string(forType: .string) ?? "<missing>")
            }
            return output
        }
        let filled = await fill()
        let ordinals = store.pasteQueue.ordinalByAssetID.values.sorted()
        let fullWing = wingLabel
        let fifo = await consume()
        record("MT-22", "fifo_and_wing_model", filled && fullWing.contains("3") && ordinals == [1, 2, 3] && fifo == texts && store.pasteQueue.isEmpty, ["tokens": fifo, "wing": fullWing, "ordinals": ordinals, "remaining": store.pasteQueue.count])
        store.setPasteQueueMode(.lifo)
        let refilled = await fill()
        store.skipNextInPasteQueue()
        let rotated = await consume()
        record("MT-22", "lifo_skip", refilled && rotated == [texts[1], texts[0], texts[2]], ["tokens": rotated])
        let filledThird = await fill()
        store.clearPasteQueue()
        record("MT-22", "clear", filledThird && store.pasteQueue.isEmpty, ["remaining": store.pasteQueue.count])
        store.stopMonitoring()
        await repository.close()
        let data = try JSONSerialization.data(withJSONObject: records, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: root.appending(path: "supplement.json"), options: .atomic)
        print(String(decoding: data, as: UTF8.self))
    }
}

