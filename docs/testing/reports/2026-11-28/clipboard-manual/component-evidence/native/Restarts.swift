import AppKit
import Foundation
import WeavePivot

struct Bad: Error {}
@main struct Restarts {
    @MainActor static func main() async {
        do {
            let root = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
            let step = CommandLine.arguments[2]
            let settings = SettingsStore(mode:.persistent(fileURL:root.appendingPathComponent("Preferences/settings.json")))
            let cfg = settings.current.userSettings
            let db = root.appendingPathComponent("Database/history.sqlite")
            let blobRoot = root.appendingPathComponent("ManagedBlobs")
            let isMemory = !cfg.clipboardPersistenceEnabled
            let blob = try ManagedBlobStore(mode:isMemory ? .memoryOnly : .persistent(rootURL:blobRoot))
            let repo = try SQLiteAssetRepository(mode:isMemory ? .memoryOnly : .persistent(databaseURL:db),blobStore:blob)
            let board = NSPasteboard.withUniqueName()
            defer { board.releaseGlobally() }
            let broker = PasteboardBroker(board:board,frontmostBundleIDProvider:{"test.example.editor"})
            let store = ClipboardStore(repository:repo,broker:broker,settings:cfg,persistentDatabaseURL:db,persistentBlobsURL:blobRoot)
            func check(_ ok:Bool,_ description:String) throws {
                print("\(ok ? "PASS" : "FAIL") MT-24 \(step) \(description)")
                if !ok { throw Bad() }
            }
            @MainActor func capture(_ value:String) async throws {
                board.prepareForNewContents(with:.currentHostOnly)
                board.setString(value,forType:.string)
                guard case .payload(let parsed) = broker.pollOnce().first, await store.ingest(payload:parsed,sourceBundleID:"test.example.editor") != nil else { throw Bad() }
            }
            @MainActor func setMode(_ persistent:Bool) async throws {
                let prefs = try settings.update { pref in pref.userSettings.clipboardPersistenceEnabled = persistent }
                await store.applySettings(prefs.userSettings)
            }
            print("PROCESS phase=\(step) pid=\(ProcessInfo.processInfo.processIdentifier)")
            let stable = "synthetic_persistent_record_73591"
            let secret = "synthetic_session_only_record_73591"
            let reopen = "synthetic_after_return_record_73591"
            await store.reload()
            switch step {
            case "write":
                try check(!isMemory && !store.isMemoryOnly,"starts persisted")
                try await capture(stable)
                try await setMode(false)
                try check(store.isMemoryOnly && !settings.current.userSettings.clipboardPersistenceEnabled,"saved memory setting, switched current repository")
                try await capture(secret)
                try check(store.items.contains { $0.readableText == secret },"session-only record visible to writer")
            case "restart":
                try check(isMemory && store.isMemoryOnly,"new process read memory setting")
                try check(store.items.isEmpty,"fresh memory history empty")
                guard let e = FileManager.default.enumerator(at:root,includingPropertiesForKeys:[.isRegularFileKey]) else { throw Bad() }
                var scanned = 0, markerSeen = false
                for case let f as URL in e {
                    guard (try f.resourceValues(forKeys:[.isRegularFileKey])).isRegularFile == true else { continue }
                    scanned += 1
                    let bytes = try Data(contentsOf:f)
                    if bytes.range(of:Data(secret.utf8)) != nil { markerSeen = true }
                }
                try check(scanned > 0 && !markerSeen,"scanned all \(scanned) app-root regular files, no session-only marker")
                try await setMode(true)
                try check(!store.isMemoryOnly && store.items.contains { $0.readableText == stable } && !store.items.contains { $0.readableText == secret },"restored preceding persistent history only")
                try await capture(reopen)
            case "recheck":
                try check(!isMemory && !store.isMemoryOnly,"third process read persisted setting")
                let values = Set(store.items.compactMap(\.readableText))
                try check(values == Set([stable,reopen]),"contains exactly two persisted records, no session-only item")
            default: throw Bad()
            }
            await store.repository.close()
        } catch { print("ABORT \(error)"); exit(2) }
    }
}
