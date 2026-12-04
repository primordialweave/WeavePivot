import AppKit
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers
import WeavePivot

/// Tests the user-facing query cache while the real pasteboard broker polls a private board.
@main struct OCRTiming {
    struct SetupError: Error {}
    @MainActor static func image(keyword: String) throws -> Data {
        guard let context = CGContext(data: nil, width: 1080, height: 360, bitsPerComponent: 8, bytesPerRow: 4320,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { throw SetupError() }
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 1080, height: 360))
        for (y, value) in [(200, "测试标题 \(keyword)"), (70, "WeavePivot \(keyword)")] {
            let title = NSAttributedString(string: value, attributes: [
                .font: NSFont(name: "PingFangSC-Semibold", size: 66) ?? NSFont.systemFont(ofSize: 66),
                .foregroundColor: NSColor.black
            ])
            context.textPosition = CGPoint(x: 60, y: y)
            CTLineDraw(CTLineCreateWithAttributedString(title), context)
        }
        let data = NSMutableData()
        guard let image = context.makeImage(),
              let output = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
        else { throw SetupError() }
        CGImageDestinationAddImage(output, image, nil)
        guard CGImageDestinationFinalize(output) else { throw SetupError() }
        return data as Data
    }

    @MainActor static func main() {
        NSApplication.shared.setActivationPolicy(.prohibited)
        Task { @MainActor in
            do {
                let mode = CommandLine.arguments[1]
                let root = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
                let board = NSPasteboard.withUniqueName()
                defer { board.releaseGlobally() }
                let blobs = try ManagedBlobStore(mode: .persistent(rootURL: root.appendingPathComponent("blobs")))
                let repo = try SQLiteAssetRepository(mode: .persistent(databaseURL: root.appendingPathComponent("history.sqlite")), blobStore: blobs)
                let broker = PasteboardBroker(board: board, frontmostBundleIDProvider: { "example.synthetic.ClipboardSource" })
                let vision = AppleVisionOCRService()
                let store = ClipboardStore(repository: repo, broker: broker, ocrService: vision, autoOCRImages: true)
                let inputs = mode == "launch" ? ["4280", "5391"] : ["6402"]
                let bitmaps = try inputs.map { try image(keyword: $0) }
                let clock = { ProcessInfo.processInfo.systemUptime }
                let stamp = { (seconds: Double) in String(format: "%.3f", seconds) }
                func write(_ message: String) { print(message); fflush(stdout) }
                store.startMonitoring()
                defer { store.stopMonitoring() }
                let launch = clock()
                let warmUp = Task { @MainActor in
                    try await Task.sleep(for: .milliseconds(800))
                    vision.warmUpIfNeeded()
                    write("INFO startup scheduled Vision warm-up at \(stamp(clock() - launch))s")
                }
                if mode == "prewarmed" { try await Task.sleep(for: .seconds(25)) }
                var checks = 0
                var failed = 0
                for (index, token) in inputs.enumerated() {
                    let previousCount = store.totalClipboardCount
                    store.searchQuery = token
                    await store.reload()
                    let t0 = clock()
                    board.prepareForNewContents(with: .currentHostOnly)
                    guard board.setData(bitmaps[index], forType: .png) else { throw SetupError() }
                    var firstCaptured: Double?
                    var firstHit: Double?
                    var seenAtOne: Bool?
                    var seenAtTwo: Bool?
                    var observedOne: Double?
                    var observedTwo: Double?
                    var lastSample = 0.0
                    var maxInterval = 0.0
                    var recognized = ""
                    while clock() - t0 < 45 {
                        let t = clock() - t0
                        maxInterval = max(maxInterval, t - lastSample)
                        lastSample = t
                        if firstCaptured == nil && store.totalClipboardCount > previousCount { firstCaptured = t }
                        let found = store.items.first { asset in asset.kind == .image && asset.ocrText?.contains(token) == true }
                        if let found, firstHit == nil {
                            firstHit = t
                            recognized = found.ocrText ?? ""
                        }
                        if t >= 1.0 && seenAtOne == nil { seenAtOne = found != nil; observedOne = t }
                        if t >= 2.0 && seenAtTwo == nil { seenAtTwo = found != nil; observedTwo = t }
                        if seenAtTwo != nil && firstHit != nil { break }
                        try await Task.sleep(for: .milliseconds(20))
                    }
                    let status = seenAtTwo == true ? "PASS" : "FAIL"
                    write("OBS mode=\(mode) image=\(index + 1) keyword=\(token) capture_s=\(firstCaptured.map(stamp) ?? "none") at1_s=\(observedOne.map(stamp) ?? "none") at1_found=\(seenAtOne == true) at2_s=\(observedTwo.map(stamp) ?? "none") at2_found=\(seenAtTwo == true) first_hit_s=\(firstHit.map(stamp) ?? "none") max_sample_interval_s=\(stamp(maxInterval))")
                    write("\(status) MT-06 matching image visible at 2s checkpoint")
                    checks += 1
                    if seenAtTwo != true { failed += 1 }
                    let asset = store.items.first { $0.ocrText?.contains(token) == true }
                    let copied: String?
                    if let asset { copied = await store.extractTextFromImage(asset, copyToPasteboard: true) } else { copied = nil }
                    let valid = recognized.contains("测试标题") && copied == recognized && board.string(forType: .string) == recognized && !recognized.isEmpty
                    write("\(valid ? "PASS" : "FAIL") MT-06 eventual search and OCR copy text=\(recognized.replacingOccurrences(of: "\n", with: " / "))")
                    checks += 1
                    if !valid { failed += 1 }
                }
                _ = try? await warmUp.value
                write("SUMMARY mode=\(mode) checks=\(checks) passed=\(checks - failed) failed=\(failed)")
                await repo.close()
                exit(failed == 0 ? 0 : 1)
            } catch { print("ERROR setup or native operation \(error)"); exit(2) }
        }
        RunLoop.main.run()
    }
}
