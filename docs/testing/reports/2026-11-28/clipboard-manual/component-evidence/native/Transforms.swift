import AppKit
import Foundation
import WeavePivot

struct Bad: Error { let note:String }
@main struct Transforms {
    @MainActor static func main() async {
        do {
            let langRoot = URL(fileURLWithPath:CommandLine.arguments[1])
            let en = Bundle(url:langRoot.appendingPathComponent("en.lproj"))!
            let zh = Bundle(url:langRoot.appendingPathComponent("zh-Hans.lproj"))!
            let board = NSPasteboard.withUniqueName()
            defer { board.releaseGlobally() }
            let repo = try SQLiteAssetRepository(mode:.memoryOnly,blobStore:ManagedBlobStore(mode:.memoryOnly))
            let store = ClipboardStore(repository:repo,broker:PasteboardBroker(board:board,frontmostBundleIDProvider:{"test.example.editor"}))
            var count = 0, failures = 0
            func check(_ success:Bool,_ label:String){ count += 1; if !success {failures += 1}; print("\(success ? "PASS" : "FAIL") \(label)") }
            let plain = "Weave 枢 /?&="
            let b64 = "V2VhdmUg5p6iIC8/Jj0="
            let encoded = "Weave%20%E6%9E%A2%20%2F%3F%26%3D"
            let rows:[(TextTransformKind,String,String)] = [
                (.trimWhitespace,"  织枢 A\n","织枢 A"),
                (.collapseNewlines,"织枢\r\n\r\n  A \n B","织枢 A B"),
                (.uppercase,"Weave 枢","WEAVE 枢"),
                (.lowercase,"Weave 枢","weave 枢"),
                (.camelCase,"wEaVe-pivot test","weavePivotTest"),
                (.urlEncode,plain,encoded),(.urlDecode,encoded,plain),
                (.base64Encode,plain,b64),(.base64Decode,b64,plain),
                (.jsonPretty,#"{"name":"WeavePivot","phase":3}"#,"{\n  \"name\" : \"WeavePivot\",\n  \"phase\" : 3\n}"),
                (.jsonMinify,"{\n\"phase\": 3, \"name\": \"WeavePivot\"\n}",#"{"name":"WeavePivot","phase":3}"#),
                (.stripMarkdown,"# 标题\n- **织枢** [Link](https://example.invalid) \u{0060}code\u{0060}","标题\n织枢 Link code")
            ]
            for (kind,input,expected) in rows {
                let item = NSPasteboardItem()
                item.setString(input,forType:.string)
                board.prepareForNewContents(with:.currentHostOnly)
                board.writeObjects([item])
                guard case .payload(let payload) = store.broker.pollOnce().first, let asset = await store.ingest(payload:payload,sourceBundleID:"test.example.editor") else { throw Bad(note:"fixture") }
                let available = AssetContextDetector.applicableTransforms(for:input)
                let output = await store.applyTransform(kind,to:asset)
                let observed = board.string(forType:.string)
                let english = en.localizedString(forKey:kind.localizationKey,value:nil,table:"Localizable")
                let chinese = zh.localizedString(forKey:kind.localizationKey,value:nil,table:"Localizable")
                check(output == expected && observed == expected && available.contains(kind) && english != kind.localizationKey && chinese != kind.localizationKey && chinese != english,"MT-08 \(kind.rawValue) available=\(available.contains(kind)) english=\(english) zh=\(chinese) board=\(String(reflecting:observed ?? "<nil>"))")
            }
            let nonJSON = AssetContextDetector.applicableTransforms(for:"普通 短语")
            check(!nonJSON.contains(.jsonPretty) && !nonJSON.contains(.jsonMinify),"MT-08 ordinary phrase has no JSON commands")
            let md = AssetContextDetector.applicableTransforms(for:"# 织枢\n- **test**")
            check(!md.contains(.jsonPretty) && !md.contains(.jsonMinify),"MT-08 Markdown has no JSON commands")
            let json = AssetContextDetector.applicableTransforms(for:#"{"name":"WeavePivot","phase":3}"#)
            check(json.contains(.jsonPretty) && json.contains(.jsonMinify),"MT-08 valid JSON exposes both JSON commands")
            let b64Available = AssetContextDetector.applicableTransforms(for:b64)
            check(b64Available.contains(.base64Decode),"MT-08 Base64 input exposes decode command")
            let nonBase = AssetContextDetector.applicableTransforms(for:"hello world")
            check(!nonBase.contains(.base64Decode),"MT-08 plain English sample hides invalid Base64 decode")
            print("SUMMARY checks=\(count) passed=\(count-failures) failed=\(failures)")
            await repo.close()
            exit(failures == 0 ? 0 : 1)
        } catch { print("ABORT \(error)"); exit(2) }
    }
}
