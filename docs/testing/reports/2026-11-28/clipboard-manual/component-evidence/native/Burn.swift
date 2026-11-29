import AppKit
import WeavePivot
import Foundation

@main
struct Burn {
    @MainActor
    static func main() {
        Task { @MainActor in
            do {
                let base = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
                let board = NSPasteboard.withUniqueName()
                defer { board.releaseGlobally() }
                var options = UserSettings.defaults
                options.ephemeralBurnMinutes = 5
                let blob = try ManagedBlobStore(mode: .persistent(rootURL: base.appendingPathComponent("blobs")))
                let repo = try SQLiteAssetRepository(mode: .persistent(databaseURL: base.appendingPathComponent("live.sqlite")), blobStore: blob)
                let broker = PasteboardBroker(board: board, frontmostBundleIDProvider: { "test.synthetic.Burn" })
                let store = ClipboardStore(repository: repo, broker: broker, settings: options)
                store.startMonitoring()
                defer { store.stopMonitoring() }
                @MainActor func capture(_ text: String) async throws -> WeaveAsset {
                    board.prepareForNewContents(with: .currentHostOnly)
                    guard board.setString(text, forType: .string) else { throw CocoaError(.fileWriteUnknown) }
                    _ = broker.pollOnce()
                    for _ in 0..<60 {
                        if let found = store.items.first(where: { $0.readableText == text }) { return found }
                        try await Task.sleep(for: .milliseconds(30))
                    }
                    throw CocoaError(.fileReadUnknown)
                }
                let ordinary = try await capture("Burn synthetic ordinary")
                let pin = try await capture("Burn synthetic pinned")
                await store.togglePin(pin)
                let desk = try await capture("Burn synthetic promoted")
                await store.promoteToDesk(desk)
                let start = Date()
                func note(_ s: String) { print(s); fflush(stdout) }
                note("PASS MT-24 0s before ordinary=\(store.items.contains { $0.id == ordinary.id }) pinned=\(store.items.contains { $0.id == pin.id && $0.isPinned }) desk=\(store.deskItems.contains { $0.id == desk.id })")
                for seconds in [270, 65] {
                    try await Task.sleep(for: .seconds(seconds))
                    let clipboard = try await repo.query(AssetQuery(scope: .clipboardHistory, limit: 50))
                    let onDesk = try await repo.query(AssetQuery(scope: .deskResident, limit: 50))
                    let elapsed = Int(Date().timeIntervalSince(start))
                    let hasOrdinary = clipboard.contains { $0.id == ordinary.id }
                    let hasPinned = clipboard.contains { $0.id == pin.id && $0.isPinned }
                    let hasDesk = onDesk.contains { $0.id == desk.id }
                    let good = hasOrdinary == (seconds == 270) && hasPinned && hasDesk
                    note("\(good ? "PASS" : "FAIL") MT-24 \(elapsed)s ordinary=\(hasOrdinary) pinned=\(hasPinned) desk=\(hasDesk)")
                    if !good { exit(2) }
                }
                await repo.close()
                exit(0)
            } catch {
                print("ERROR MT-24 \(error)")
                exit(1)
            }
        }
        RunLoop.main.run()
    }
}
