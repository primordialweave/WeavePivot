import AppKit
import SwiftUI
import WeavePivot
import Foundation

@main struct Supplement {
    @MainActor static func main() {
        NSApplication.shared.setActivationPolicy(.prohibited)
        Task { @MainActor in
            do {
                let root = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
                let imageURL = URL(fileURLWithPath:CommandLine.arguments[2])
                let bytes = try Data(contentsOf:imageURL)
                let blob = try ManagedBlobStore(mode:.persistent(rootURL:root.appendingPathComponent("blobs")))
                let repo = try SQLiteAssetRepository(mode:.persistent(databaseURL:root.appendingPathComponent("history.sqlite")),blobStore:blob)
                let board = NSPasteboard.withUniqueName()
                defer { board.releaseGlobally() }
                let broker = PasteboardBroker(board:board,frontmostBundleIDProvider: { "test.synthetic.App" })
                let store = ClipboardStore(repository:repo,broker:broker,autoOCRImages:true)
                var count = 0, failed = 0
                @MainActor func check(_ good:Bool,_ label:String) {
                    count += 1
                    if !good { failed += 1 }
                    print("\(good ? "PASS" : "FAIL") \(label)"); fflush(stdout)
                }
                @MainActor func wait(_ action: @MainActor () -> Bool) async throws {
                    for _ in 0..<100 where !action() { try await Task.sleep(for:.milliseconds(30)) }
                }
                @MainActor func send(_ text:String) {
                    board.prepareForNewContents(with:.currentHostOnly)
                    board.setString(text,forType:.string)
                    _ = broker.pollOnce()
                }
                store.startMonitoring()
                defer { store.stopMonitoring() }
                let start = Date()
                board.prepareForNewContents(with:.currentHostOnly)
                board.setData(bytes,forType:.png)
                _ = broker.pollOnce()
                store.searchQuery = "4280"
                try await Task.sleep(for:.seconds(2))
                await store.reload()
                check(store.items.contains { $0.kind == .image && $0.ocrText?.contains("4280") == true },"MT-06 automatic image OCR query at \(String(format:"%.3f", Date().timeIntervalSince(start)))s")
                while Date().timeIntervalSince(start) < 28 && !store.items.contains(where: { $0.ocrText?.contains("4280") == true }) { try await Task.sleep(for:.milliseconds(100)) }
                let recognized = store.items.first?.ocrText ?? ""
                check(recognized.contains("4280") && recognized.contains("测试标题"),"MT-06 automatic OCR result available by \(String(format:"%.3f",Date().timeIntervalSince(start)))s")
                store.searchQuery = ""; await store.reload()
                send("织枢剪贴板")
                try await wait { store.items.contains { $0.readableText == "织枢剪贴板" } }
                guard let asset = store.items.first(where:{ $0.readableText == "织枢剪贴板" }) else { throw CocoaError(.fileReadUnknown) }
                for q in ["织枢","zs","zhishu"] {
                    let matches = ClipboardAdvancedMatcher.matches(asset:asset,query:q,mode:.standard,mistEnabled:false)
                    let title = ClipboardSearchHighlighter.attributedText(asset.preferredDisplayTitle,query:q,mode:.standard,mistEnabled:false)
                    let count = title.runs.filter { $0.backgroundColor != nil }.count
                    check(matches && count > 0,"MT-13 native row title query=\(q) returned=\(matches) highlighted-runs=\(count)")
                }
                var settings = store.settings
                settings.customSensitiveRegexPatterns = [#"SECRET-\\d{4}"#]
                await store.applySettings(settings)
                send("SECRET-2026")
                try await Task.sleep(for:.milliseconds(500))
                check(!store.items.contains { $0.readableText == "SECRET-2026" },"MT-23 AS-WRITTEN two literal backslashes blocked custom fixture")
                let beforeQueue = ["第一项","第二项","第三项"]
                store.setPasteQueueActive(true)
                for val in beforeQueue {
                    send(val)
                    try await wait { store.items.contains { $0.readableText == val } }
                }
                check(store.pasteQueue.count == 3,"MT-22 captured three into FIFO")
                var observed:[String] = []
                for _ in 0..<3 {
                    _ = await store.popAndPasteNextFromQueue(yieldFocus:false)
                    observed.append(board.string(forType:.string) ?? "<nil>")
                }
                check(observed == beforeQueue && store.pasteQueue.isEmpty,"MT-22 FIFO actual pasteboard sequence \(observed.joined(separator:","))")
                let three = beforeQueue.compactMap { val in store.items.first { $0.readableText == val } }
                store.enqueueToPasteQueue(three.map(\.id))
                store.setPasteQueueMode(.lifo)
                store.skipNextInPasteQueue()
                observed = []
                for _ in 0..<3 { _ = await store.popAndPasteNextFromQueue(yieldFocus:false); observed.append(board.string(forType:.string) ?? "<nil>") }
                check(observed == ["第二项","第一项","第三项"],"MT-22 LIFO skip actual pasteboard sequence \(observed.joined(separator:","))")
                for sep in ["\n",","," "," | "] {
                    _ = await store.mergeAndCopy(three,separator:sep)
                    check(board.string(forType:.string) == beforeQueue.joined(separator:sep),"MT-11 merge separator \(String(reflecting:sep))")
                }
                await store.promoteBatchToDesk(Set(three.map(\.id)))
                check(three.allSatisfy { item in store.deskItems.contains { $0.id == item.id } },"MT-11 batch promotes all three")
                let watchDir = root.appendingPathComponent("screenshots",isDirectory:true)
                try FileManager.default.createDirectory(at:watchDir,withIntermediateDirectories:true)
                let watcher = SystemScreenshotWatcher()
                var deliveries = 0
                let started = watcher.start(directory:watchDir) { url in
                    Task { @MainActor in
                        _ = await store.ingestScreenshotFile(url)
                        deliveries += 1
                    }
                }
                defer { watcher.stop() }
                for name in ["Screenshot synthetic one.png","截屏 synthetic two.png"] {
                    let input = watchDir.appendingPathComponent(name)
                    try bytes.write(to:input,options:.atomic)
                    let expected = name.contains("one") ? 1 : 2
                    try await wait { deliveries >= expected }
                }
                let ss = try await repo.query(AssetQuery(scope:.clipboardHistory,kind:.image,limit:100)).filter { $0.sourceBundleID == "com.apple.screencaptureui" }
                let sourcePreserved = try Data(contentsOf:watchDir.appendingPathComponent("Screenshot synthetic one.png")) == bytes
                check(started && deliveries == 2 && ss.count == 1 && ss[0].scopes.contains(.deskResident) && sourcePreserved,"MT-25 actual DispatchSource events=\(deliveries) duplicate content history rows=\(ss.count) original bytes preserved=\(sourcePreserved)")
                watcher.stop()
                try bytes.write(to:watchDir.appendingPathComponent("Screenshot after stop.png"),options:.atomic)
                try await Task.sleep(for:.milliseconds(500))
                check(!watcher.isWatching && deliveries == 2,"MT-25 stopped watcher saw no third screenshot")
                print("SUMMARY checks=\(count) passed=\(count-failed) failed=\(failed)")
                await repo.close()
                exit(failed == 0 ? 0 : 1)
            } catch { print("ABORT \(error)"); exit(2) }
        }
        RunLoop.main.run()
    }
}
