import AppKit
import ClipboardDomain
import ClipboardPlatform
import ClipboardStorage
import Foundation

@MainActor
enum ClipboardExperiment {
    static func emit(_ record: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: record, options: [.sortedKeys]),
              let line = String(data: data, encoding: .utf8) else { return }
        print(line)
        fflush(stdout)
    }

    static func run() async -> Bool {
        var passed = 0; var failed = 0
        func check(_ id: String, _ value: @autoclosure () -> Bool) {
            let ok = value(); ok ? (passed += 1) : (failed += 1)
            emit(["check": id, "status": ok ? "pass" : "fail"])
        }
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let reader = PasteboardReader(board: board, maxPayloadBytes: 4 * 1024 * 1024)
        let history = ClipHistory(maxCount: 100, maxPayloadBytes: 4 * 1024 * 1024,
                                  maxHistoryBytes: 16 * 1024 * 1024, dedup: .moveExistingToFront,
                                  unknownSourcePolicy: .allowWithLimitations)
        let observer = ClipboardObserver(reader: reader, history: history,
                                         minimumInterval: 0.1, maximumInterval: 1.6)
        emit(["scope": "synthetic named NSPasteboard; general never obtained/read/written",
              "accessBehavior": reader.accessDescription, "sourceAttribution": "unknown",
              "os": ProcessInfo.processInfo.operatingSystemVersionString])

        func write(_ data: Data, _ type: NSPasteboard.PasteboardType) {
            board.clearContents()
            let item = NSPasteboardItem(); item.setData(data, forType: type)
            check("named-write-\(type.rawValue)", board.writeObjects([item]))
            observer.poll()
        }
        func copyBack(_ record: ClipRecord, id: String) {
            let target = NSPasteboard.withUniqueName(); defer { target.releaseGlobally() }
            let item = NSPasteboardItem()
            item.setData(record.payload.data, forType: .init(record.payload.contentType))
            let wrote = target.writeObjects([item])
            let targetReader = PasteboardReader(board: target, maxPayloadBytes: 4 * 1024 * 1024)
            let matches = targetReader.readPayloads().contains { result in
                if case .payload(let payload) = result { return payload.kind == record.payload.kind && payload.data == record.payload.data }
                return false
            }
            check(id, wrote && matches)
        }
        let text = Data("织枢 synthetic 🧵\nsecond line".utf8)
        write(text, .string)
        check("unicode-round-trip", observer.history.entries.first?.payload.data == text)
        check("text-search", observer.history.search("second line").count == 1)
        let firstID = observer.history.entries.first?.id
        write(text, .string)
        check("duplicate-id-preserved", observer.history.entries.count == 1 && observer.history.entries.first?.id == firstID)
        if let record = observer.history.entries.first { copyBack(record, id: "text-copy-back-from-history") }

        observer.pause()
        let readsBeforePause = reader.dataReads
        board.clearContents(); board.setString("pause-only synthetic fixture", forType: .string)
        observer.poll()
        check("paused-no-payload-read", reader.dataReads == readsBeforePause)
        observer.resume(); observer.stop(); observer.poll()
        check("resume-does-not-backfill-paused-content", reader.dataReads == readsBeforePause && observer.history.entries.count == 1)

        if let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 8, pixelsHigh: 8, bitsPerSample: 8,
                                          samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                          colorSpaceName: .deviceRGB, bytesPerRow: 32, bitsPerPixel: 32) {
            if let address = bitmap.bitmapData { memset(address, 0x80, 8 * 8 * 4) }
            if let png = bitmap.representation(using: .png, properties: [:]), let tiff = bitmap.tiffRepresentation {
                write(png, .png); check("png-typed", observer.history.entries.first?.payload.kind == .image)
                if let record = observer.history.entries.first { copyBack(record, id: "png-copy-back-from-history") }
                write(tiff, .tiff); check("tiff-typed", observer.history.entries.first?.payload.kind == .image)
                if let record = observer.history.entries.first { copyBack(record, id: "tiff-copy-back-from-history") }
            } else { check("synthetic-image-fixture", false) }
        } else { check("synthetic-image-fixture", false) }
        write(Data("https://example.invalid/poc".utf8), .URL)
        check("url-typed", observer.history.entries.first?.payload.kind == .url)
        write(Data("{\\rtf1 synthetic fixture}".utf8), .rtf)
        check("rtf-opaque", observer.history.entries.first?.payload.kind == .richText)
        write(Data("<b>synthetic fixture</b>".utf8), .html)
        check("html-opaque", observer.history.entries.first?.payload.kind == .html)

        let sensitive = NSPasteboardItem(); sensitive.setString("synthetic sensitive fixture", forType: .string)
        sensitive.setData(Data(), forType: .init("org.nspasteboard.ConcealedType"))
        board.clearContents(); board.writeObjects([sensitive])
        let sensitiveReads = reader.dataReads; observer.poll()
        check("sensitive-marker-read-gate", reader.dataReads == sensitiveReads && observer.issues.last == .sensitiveMarker)
        write(Data(repeating: 65, count: 4 * 1024 * 1024 + 1), .string)
        check("large-payload-refused", observer.issues.last == .tooLarge)

        // Controlled burst establishes latest-only behavior, not lossless event history.
        for index in 0..<20 { board.clearContents(); board.setString("synthetic burst \(index)", forType: .string) }
        let beforeBurst = observer.history.entries.count; observer.poll()
        check("burst-latest-only", observer.history.entries.count == beforeBurst + 1)
        check("change-jump-limitation-visible", observer.counters.changeJumpObservations > 0)

        let fixtureRoot = FileManager.default.temporaryDirectory.appendingPathComponent("WeavePivotClipboardFixture-" + UUID().uuidString)
        do {
            try FileManager.default.createDirectory(at: fixtureRoot, withIntermediateDirectories: false)
            defer { try? FileManager.default.removeItem(at: fixtureRoot) } // Our synthetic root only.
            let sentinel = fixtureRoot.appendingPathComponent("external-fixture.txt")
            let sentinelData = Data("synthetic external source".utf8)
            try sentinelData.write(to: sentinel)
            write(Data(sentinel.absoluteString.utf8), .fileURL)
            check("file-reference-typed", observer.history.entries.first?.payload.kind == .fileReference)
            let cache = try OwnedClipCache(root: fixtureRoot.appendingPathComponent("owned-cache"))
            try await cache.synchronize(observer.history.entries)
            let reloaded = try await cache.load()
            check("owned-cache-reload", reloaded == observer.history.entries)
            var restored = history
            try restored.restoreEntries(reloaded)
            check("history-restored-from-synthetic-cache", restored.entries == observer.history.entries)
            if let entry = observer.history.entries.first {
                write(entry.payload.data, .init(entry.payload.contentType))
                check("copy-back-to-named-board", reader.readPayloads().contains { result in
                    if case .payload(let payload) = result { return payload.data == entry.payload.data }
                    return false
                })
            }
            observer.clear()
            try await cache.clear()
            let ownedCount = try await cache.ownedFileCount()
            let afterClear = try await cache.load()
            check("clear-owned-files", ownedCount == 0 && afterClear.isEmpty)
            let afterClearSentinel = try Data(contentsOf: sentinel)
            check("external-source-preserved", afterClearSentinel == sentinelData)
            let readsAfterClear = reader.dataReads; observer.poll()
            check("clear-no-current-recollection", reader.dataReads == readsAfterClear && observer.history.entries.isEmpty)
        } catch {
            // Error type/code only: do not print paths or clipboard payloads.
            emit(["cacheExperiment": "failed", "errorType": String(reflecting: type(of: error))])
            check("owned-cache-experiment", false)
        }

        board.clearContents(); observer.clear(); observer.start()
        await sleep(3) // Let the adaptive observer settle before measuring idle.
        for sample in 1...3 {
            let start = ProcessMetrics.sample(); let wall = ProcessInfo.processInfo.systemUptime
            let polls = observer.counters.polls; let reads = observer.counters.payloadReadCalls
            await sleep(4)
            let finish = ProcessMetrics.sample(); let elapsed = ProcessInfo.processInfo.systemUptime - wall
            var record: [String: Any] = ["idleSample": sample, "seconds": elapsed,
                "processCPUPercent": 100 * (finish.cpuSeconds - start.cpuSeconds) / elapsed,
                "polls": observer.counters.polls - polls, "payloadReadCalls": observer.counters.payloadReadCalls - reads,
                "pollIntervalSeconds": observer.backoff.interval, "machPowerStatus": finish.machPowerStatus]
            if let bytes = finish.residentBytes { record["residentBytes"] = bytes }
            if let a = start.interruptWakeups, let b = finish.interruptWakeups { record["interruptWakeupsPerSecond"] = Double(b - a) / elapsed }
            if let a = start.platformIdleWakeups, let b = finish.platformIdleWakeups { record["platformIdleWakeupsPerSecond"] = Double(b - a) / elapsed }
            emit(record)
            check("idle-no-payload-read-\(sample)", observer.counters.payloadReadCalls == reads)
        }
        observer.stop(); observer.pause()
        let stoppedPolls = observer.counters.polls
        await sleep(0.2)
        check("observer-stopped", observer.counters.polls == stoppedPolls && !observer.running)
        emit(["total": passed + failed, "passed": passed, "failed": failed, "skipped": 0])
        return failed == 0
    }

    private static func sleep(_ seconds: Double) async {
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }
}
