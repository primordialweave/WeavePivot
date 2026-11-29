import AppKit
import SwiftUI
@testable import WeavePivot

@MainActor enum MTCapture {
    static var entries:[JadeMenuEntry] = []
    static var copiedLabelTimes:[Double] = []
}
extension JadeCommandMenu {
    @MainActor func observeMT08() -> some View {
        onAppear { MTCapture.entries = entries() }
    }
}

@main struct FeedbackProbe {
    @MainActor static func main(){
        NSApplication.shared.setActivationPolicy(.prohibited)
        Task { @MainActor in
            do {
                let root = URL(fileURLWithPath:CommandLine.arguments[1])
                let zh = Bundle(url:root.appendingPathComponent("zh-Hans.lproj"))!
                let board = NSPasteboard.withUniqueName()
                defer { board.releaseGlobally() }
                let repo = try SQLiteAssetRepository(mode:.memoryOnly,blobStore:ManagedBlobStore(mode:.memoryOnly))
                let store = ClipboardStore(repository:repo,broker:PasteboardBroker(board:board,frontmostBundleIDProvider:{ "test.synthetic.Editor" }))
                let input = "WeavePivot hello"
                board.prepareForNewContents(with:.currentHostOnly)
                board.setString(input,forType:.string)
                guard case .payload(let p) = store.broker.pollOnce().first, let _ = await store.ingest(payload:p,sourceBundleID:"com.apple.Terminal") else { exit(2) }
                let view = ClipboardHubView(store:store) { key in
                    if key == "clipboard.copied" { MTCapture.copiedLabelTimes.append(ProcessInfo.processInfo.systemUptime) }
                    return zh.localizedString(forKey:key,value:nil,table:"Localizable")
                }
                let host = NSHostingView(rootView:view.frame(width:1250,height:790))
                let win = NSWindow(contentRect:NSRect(x:0,y:0,width:1250,height:790),styleMask:[.borderless],backing:.buffered,defer:false)
                win.contentView = host
                win.setContentSize(NSSize(width:1250,height:790))
                @MainActor func pump() async throws {
                    host.layoutSubtreeIfNeeded()
                    if let rep = host.bitmapImageRepForCachingDisplay(in:host.bounds) { host.cacheDisplay(in:host.bounds,to:rep) }
                    try await Task.sleep(for:.milliseconds(40))
                }
                for _ in 0..<15 where MTCapture.entries.isEmpty { try await pump() }
                guard let entry = MTCapture.entries.first(where:{ $0.id == "inspector.transform.uppercase" }),
                      case .action(let title,_,_,_,_,let enabled,let action) = entry.kind else {
                    print("NOT RUN did not obtain mounted inspector menu"); exit(2)
                }
                print("PASS MT-08 mounted localized product inspector commands=\(MTCapture.entries.count) uppercase=\(title) enabled=\(enabled) windowVisible=\(win.isVisible)")
                let wasAbsent = MTCapture.copiedLabelTimes.isEmpty
                let start = ProcessInfo.processInfo.systemUptime
                action()
                for _ in 0..<14 where MTCapture.copiedLabelTimes.isEmpty { try await pump() }
                let phrase = zh.localizedString(forKey:"clipboard.copied",value:nil,table:"Localizable")
                let good = wasAbsent && !MTCapture.copiedLabelTimes.isEmpty && board.string(forType:.string) == input.uppercased()
                print("\(good ? "PASS" : "FAIL") MT-08 rendering inspector computed feedback=\(phrase) initialAbsence=\(wasAbsent) appearedSeconds=\(MTCapture.copiedLabelTimes.first.map{ String(format:"%.3f",$0-start) } ?? "none") board=\(board.string(forType:.string) ?? "nil")")
                print("SUMMARY checks=2 passed=\(good ? 2 : 1) failed=\(good ? 0 : 1)")
                await repo.close()
                exit(good ? 0 : 1)
            } catch { print("ABORT \(error)"); exit(2) }
        }
        RunLoop.main.run()
    }
}
