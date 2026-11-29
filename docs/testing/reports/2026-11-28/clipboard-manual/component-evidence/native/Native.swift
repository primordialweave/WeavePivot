import AppKit
import CoreText
import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers
import WeavePivot

struct InputError: Error { let note: String }
@MainActor final class Harness {
    let base: URL
    let board = NSPasteboard.withUniqueName()
    let reporter: (String) -> Void
    var sourceID = "com.apple.Safari"
    var broker: PasteboardBroker!
    var repo: SQLiteAssetRepository!
    var store: ClipboardStore!
    var checks = 0
    var failures = 0
    init(_ base: URL, reporter: @escaping (String) -> Void) { self.base = base; self.reporter = reporter }
    func connect() throws {
        let blob = try ManagedBlobStore(mode: .persistent(rootURL: base.appendingPathComponent("blobs")))
        repo = try SQLiteAssetRepository(mode: .persistent(databaseURL: base.appendingPathComponent("history.sqlite")), blobStore: blob)
        broker = PasteboardBroker(board: board, frontmostBundleIDProvider: { [weak self] in self?.sourceID })
        store = ClipboardStore(repository: repo, broker: broker, quickLookController: ClipboardQuickLookController(stagingDirectory: base.appendingPathComponent("preview")))
    }
    func check(_ passed: Bool, _ title: String) {
        checks += 1
        if !passed { failures += 1 }
        reporter("\(passed ? "PASS" : "FAIL") \(title)")
    }
    func send(_ pairs: [(NSPasteboard.PasteboardType,Data)]) throws -> [PasteboardParseOutcome] {
        board.prepareForNewContents(with: .currentHostOnly)
        let item = NSPasteboardItem()
        for (type,bytes) in pairs { if !item.setData(bytes, forType: type) { throw InputError(note:"fixture type") } }
        guard board.writeObjects([item]) else { throw InputError(note:"fixture board") }
        return broker.pollOnce()
    }
    func save(_ pairs: [(NSPasteboard.PasteboardType,Data)]) async throws -> WeaveAsset {
        guard case .payload(let parsed) = try send(pairs).first,
              let saved = await store.ingest(payload: parsed, sourceBundleID: sourceID) else { throw InputError(note:"capture \(pairs.first!.0.rawValue)") }
        return saved
    }
    func query(_ text: String) async -> [WeaveAsset] {
        store.searchQuery = text
        await store.reload()
        return store.items
    }
    func synthImage() throws -> CGImage {
        let w = 1080, h = 360
        guard let ctx = CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:w*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue) else { throw InputError(note:"context") }
        ctx.setFillColor(gray:1,alpha:1); ctx.fill(CGRect(x:0,y:0,width:w,height:h))
        for (y,text) in [(200,"测试标题 4280"),(70,"WeavePivot 4280")] {
            let attr = NSAttributedString(string:text,attributes:[.font:NSFont(name:"PingFangSC-Semibold",size:66) ?? NSFont.systemFont(ofSize:66), .foregroundColor:NSColor.black])
            ctx.textPosition = CGPoint(x:60,y:y)
            CTLineDraw(CTLineCreateWithAttributedString(attr),ctx)
        }
        guard let img = ctx.makeImage() else { throw InputError(note:"bitmap") }
        return img
    }
    func encode(_ image: CGImage,_ type: UTType) throws -> Data {
        let buf = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(buf, type.identifier as CFString, 1,nil) else {throw InputError(note:type.identifier)}
        CGImageDestinationAddImage(dest,image,nil)
        guard CGImageDestinationFinalize(dest) else {throw InputError(note:type.identifier)}
        return buf as Data
    }
    func run() async throws {
        try connect()
        let text = "织枢剪贴板 WeavePivot"
        let attributed = NSAttributedString(string:text,attributes:[.font:NSFont.boldSystemFont(ofSize:23),.foregroundColor:NSColor.systemRed,.link:URL(string:"https://example.invalid/synthetic")!])
        let rtf = try attributed.data(from:NSRange(location:0,length:attributed.length),documentAttributes:[.documentType:NSAttributedString.DocumentType.rtf])
        let rich = try await save([(.rtf,rtf),(.string,Data(text.utf8))])
        let hit = await query("织枢剪贴板")
        check(hit.contains { $0.id == rich.id },"MT-02 rich indexed")
        _ = await query("")
        let result = await store.pasteOrCopy(rich)
        let editor = NSTextView(frame:NSRect(x:0,y:0,width:1000,height:400))
        editor.isRichText = true
        let inserted = editor.readSelection(from:board,type:.rtf)
        let attrs = editor.textStorage?.attributes(at:0,effectiveRange:nil) ?? [:]
        let bold = (attrs[.font] as? NSFont).map { NSFontManager.shared.traits(of:$0).contains(.boldFontMask) } ?? false
        let rgb = (attrs[.foregroundColor] as? NSColor)?.usingColorSpace(.sRGB)
        let link = String(describing:attrs[.link])
        let red = rgb.map { $0.redComponent > 0.7 && $0.greenComponent < 0.5 } ?? false
        check(inserted && editor.string == text && bold && red && link.contains("example.invalid") && board.data(forType:.rtf) == rtf,"MT-02 offscreen native NSTextView RTF text/bold/color/link; inserted=\(inserted) bold=\(bold) red=\(red)")
        check(result == .copiedOnly && board.string(forType:.string) == text,"MT-10 default copy-only")
        _ = await store.pasteOrCopy(rich, plainTextOnly:true)
        let plainEditor = NSTextView(frame:.zero); plainEditor.isRichText = true
        let plainInserted = plainEditor.readSelection(from:board,type:.string)
        check(plainInserted && plainEditor.string == text && board.availableType(from:[.html,.rtf]) == nil,"MT-02 native receiver plain-only; no RTF/HTML representation")
        let html = Data("<p><b>织枢 HTML</b> <a href='https://example.invalid/'>Link</a></p>".utf8)
        let htmlAsset = try await save([(.html,html)])
        _ = await store.copyBack(htmlAsset)
        check(board.data(forType:.html) == html && board.string(forType:.string)?.contains("织枢 HTML") == true,"MT-02 original HTML + extracted plain sibling")
        let img = try synthImage()
        var png = Data()
        var pngAsset: WeaveAsset?
        for type in [UTType.png,.jpeg,.heic,.tiff] {
            do {
                let bytes = try encode(img,type)
                let pbType = NSPasteboard.PasteboardType(type.identifier)
                let asset = try await save([(pbType,bytes)])
                _ = await store.copyBack(asset)
                let nativeDecoder = NSImage(pasteboard:board)
                let preserved = board.data(forType:pbType) == bytes
                let dims = nativeDecoder?.representations.contains { $0.pixelsWide == 1080 && $0.pixelsHigh == 360 } == true
                check(preserved && dims,"MT-03 \(type.identifier) bytes=\(bytes.count) exact=\(preserved) NSImage decoded 1080x360=\(dims)")
                if type == .png { png = bytes; pngAsset = asset; try png.write(to:base.appendingPathComponent("OCR-synthetic.png")) }
                store.ensureImageMetadata(for:asset)
                for _ in 0..<60 where store.imageMetadata[asset.id] == nil { try await Task.sleep(for:.milliseconds(20)) }
                let meta = store.imageMetadata[asset.id]
                check(meta?.pixelWidth == 1080 && meta?.pixelHeight == 360 && asset.byteCount == bytes.count,"MT-05 image metadata \(meta?.summaryLabel ?? "none") bytes=\(asset.byteCount)")
            } catch { check(false,"MT-03 \(type.identifier) error=\(error)") }
        }
        if let asset = pngAsset {
            let start = Date()
            let recognized = await store.extractTextFromImage(asset,copyToPasteboard:true) ?? ""
            let written = board.string(forType:.string)
            let images = await query("4280")
            check(recognized.contains("4280") && recognized.contains("测试标题") && written == recognized && images.contains { $0.id == asset.id },"MT-06 real Vision/SQLite search + copy \(String(format:"%.3f",Date().timeIntervalSince(start)))s recognized=\(recognized.replacingOccurrences(of:"\n",with:" / "))")
            _ = await query("")
            store.setMistEnabled(true)
            for needle in ["织枢","zs","4280"] {
                let hidden = await query(needle)
                check(hidden.isEmpty,"MT-21 main store mist search hides \(needle) count=\(hidden.count)")
            }
            store.setMistEnabled(false)
            _ = await query("")
        }
        let external = base.appendingPathComponent("test-safe.txt")
        let original = Data("Synthetic external fixture — 4280\n".utf8)
        try original.write(to:external)
        let attrBefore = try FileManager.default.attributesOfItem(atPath:external.path)
        let fileAsset = try await save([(.fileURL,Data(external.absoluteString.utf8))])
        let externalPreview = await store.quickLookController.preparePreviewURL(for:fileAsset,repository:repo)
        let provider = ClipboardDragProviderFactory.makeItemProvider(for:fileAsset,repository:repo,stagingDirectory:base.appendingPathComponent("drag"))
        let received = await withCheckedContinuation { (c: CheckedContinuation<Data?,Never>) in
            _ = provider.loadDataRepresentation(forTypeIdentifier:UTType.fileURL.identifier) { bytes,_ in c.resume(returning:bytes) }
        }
        let providerURL = received.flatMap { URL(dataRepresentation:$0, relativeTo:nil) }
        check(externalPreview?.standardizedFileURL == external.standardizedFileURL && providerURL?.standardizedFileURL == external.standardizedFileURL,"MT-09 actual NSItemProvider URL + prepared QuickLook URL refer to original")
        store.quickLookController.cleanUpStagedFiles()
        await store.remove(fileAsset)
        let after = try Data(contentsOf:external)
        let attrAfter = try FileManager.default.attributesOfItem(atPath:external.path)
        check(after == original && attrBefore[.systemFileNumber] as? NSNumber == attrAfter[.systemFileNumber] as? NSNumber && attrBefore[.modificationDate] as? Date == attrAfter[.modificationDate] as? Date && !store.items.contains { $0.id == fileAsset.id },"MT-09 removal and preview cleanup preserved external bytes/inode/mtime")
        let marker = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
        check(try send([(marker,Data("1".utf8)),(.string,Data("fake concealed".utf8))]) == [.rejected(.sensitiveMarker)],"MT-04 concealed marker")
        sourceID = "com.apple.Passwords"
        check(try send([(.string,Data("test password manager".utf8))]).isEmpty,"MT-04 simulated Passwords source exclusion")
        sourceID = "com.apple.Safari"
        store.pause(duration:900)
        check(try send([(.string,Data("paused-secret".utf8))]).isEmpty,"MT-04 pause")
        store.resume()
        check(broker.pollOnce().isEmpty,"MT-04 resume did not backfill")
        let plain = try await save([(.string,Data("post-resume fixture".utf8))])
        check(plain.readableText == "post-resume fixture","MT-04 capture after resume")
        let color = try await save([(.string,Data("#2E7D6B".utf8))])
        let upper = await store.applyTransform(.uppercase,to:plain)
        check(upper == "POST-RESUME FIXTURE" && board.string(forType:.string) == upper,"MT-08 transformed output on named board")
        for s in ["zs","zhishu"] {
            let matched = await query(s)
            check(matched.contains { $0.id == rich.id },"MT-13 pinyin \(s)")
        }
        store.searchMode = .regex
        let hex = await query("^#[0-9A-F]{6}$")
        check(hex.contains { $0.id == color.id } && hex.count == 1,"MT-13 anchored HEX count=\(hex.count)")
        _ = await query("[abc")
        check(!store.isSearchRegexValid,"MT-13 invalid regex nonfatal")
        store.searchMode = .standard; _ = await query("")
        var options = store.settings
        options.customSensitiveRegexPatterns = [#"SECRET-\d{4}"#]
        options.excludedClipboardBundleIDs.insert("com.apple.Terminal")
        await store.applySettings(options)
        for key in ["sk-test_1234567890abcdefghijklmnop","-----BEGIN RSA PRIVATE KEY-----","SECRET-2026"] {
            check(try send([(.string,Data(key.utf8))]) == [.rejected(.sensitiveContentPattern)],"MT-23 rejection for plan fixture \(key.hasPrefix("sk-") ? "API" : key.hasPrefix("-----") ? "PEM" : "custom")")
        }
        let control = try await save([(.string,Data("ordinary safe control".utf8))])
        check(control.readableText == "ordinary safe control","MT-23 ordinary control admitted")
        sourceID = "com.apple.Terminal"
        check(try send([(.string,Data("excluded synthetic".utf8))]).isEmpty,"MT-23 simulated excluded source skipped")
        sourceID = "com.apple.Safari"
        options.captureImagesEnabled = false
        await store.applySettings(options)
        check(try send([(.png,png)]) == [.rejected(.filteredByPolicy)],"MT-24 image disabled")
        options.captureImagesEnabled = true
        await store.applySettings(options)
        let meta = await store.updateAssetMetadata(plain,customAlias:"测试库只读提示",tags:["ops","prod"])
        check(meta?.customAlias == "测试库只读提示","MT-12 alias persisted at edit")
        await repo.close()
        try connect()
        let reopened = await query("只读提示")
        check(reopened.contains { $0.id == plain.id && $0.customAlias == "测试库只读提示" && Set($0.tags) == Set(["ops","prod"]) } && store.availableTags.contains("ops"),"MT-12 reopened persistent SQLite, two tags, alias search")
        _ = await query("")
        for id in ["com.apple.Safari","com.apple.Notes","com.apple.Terminal"] {
            sourceID = id
            let src = try await save([(.string,Data("Source \(id)".utf8))])
            let info = SourceAppMetadataResolver.shared.resolve(bundleID:src.sourceBundleID,fallbackName:"unknown")
            store.selectedSourceBundleID = id; await store.reload()
            check(info.icon != nil && info.displayName != id && store.items.contains { $0.id == src.id } && store.items.allSatisfy { $0.sourceBundleID == id },"MT-01 known source \(id) resolves OS icon & friendly name, filters only that bundle ID")
            store.selectedSourceBundleID = nil; await store.reload()
        }
        let paths = [base.appendingPathComponent("history.sqlite"),base.appendingPathComponent("history.sqlite-wal")]
        await store.setMemoryOnly(true)
        let markerText = "only-in-memory-4280-xyz"
        _ = try await save([(.string,Data(markerText.utf8))])
        check(store.items.contains { $0.readableText == markerText } && store.isMemoryOnly,"MT-24 memory live")
        await repo.close()
        try connect()
        let reset = await query(markerText)
        let bytesFound = paths.contains { url in (try? Data(contentsOf:url).range(of:Data(markerText.utf8))) != nil }
        check(reset.isEmpty && !bytesFound,"MT-24 fresh repository has no transient item, marker absent from isolated SQLite/WAL")
        await repo.close()
    }
}
@main struct Native {
    @MainActor static func main() {
        NSApplication.shared.setActivationPolicy(.prohibited)
        Task { @MainActor in
            let runner = Harness(URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true),reporter:{ print($0); fflush(stdout) })
            do { try await runner.run() }
            catch { runner.check(false,"ABORT \(error)") }
            runner.board.releaseGlobally()
            print("SUMMARY checks=\(runner.checks) passed=\(runner.checks-runner.failures) failed=\(runner.failures)")
            exit(runner.failures == 0 ? 0 : 1)
        }
        RunLoop.main.run()
    }
}
