import AppKit
import SwiftUI
import WeavePivot

struct SilentHaptics: WeaveHapticsPerforming {
    @MainActor func perform(_ kind: WeaveHapticKind, reduceMotion: Bool) {}
}
@main @MainActor struct Probe {
    static let dir = URL(fileURLWithPath: CommandLine.arguments[1])
    static let localized = Bundle(path: CommandLine.arguments[2])!
    static var failures = 0
    static var checks = 0
    static func log(_ data: [String: Any]) {
        let raw = try! JSONSerialization.data(withJSONObject: data, options: [.sortedKeys, .withoutEscapingSlashes])
        print(String(decoding: raw, as: UTF8.self))
    }
    static func check(_ id: String, _ ok: Bool, _ detail: String = "") {
        checks += 1
        failures += ok ? 0 : 1
        log(["check":id, "ok":ok, "detail":detail])
    }
    static func spin(_ sec: Double) {
        RunLoop.main.run(until: Date().addingTimeInterval(sec))
    }
    static func snapshot(_ panel: NSWindow, _ name: String) {
        guard let v=panel.contentView else { return }
        v.layoutSubtreeIfNeeded()
        panel.displayIfNeeded()
        let bitmap = v.bitmapImageRepForCachingDisplay(in:v.bounds)!
        v.cacheDisplay(in:v.bounds,to:bitmap)
        try! bitmap.representation(using:.png, properties:[:])!.write(to:dir.appendingPathComponent(name+".png"))
        log(["raster":name, "width":bitmap.pixelsWide, "height":bitmap.pixelsHigh, "ordered":panel.isVisible])
    }
    static func host(_ assets:[WeaveAsset], search:Bool) -> WeaveWeftHost {
        let h=WeaveWeftHost(localize:{localized.localizedString(forKey:$0,value:$0,table:nil)}, haptics:SilentHaptics())
        h.updateAssets(assets)
        h.reveal(openSearch:search,ignoreFullScreenCheck:true) // Live mode is false; no panel, monitors or ordering.
        return h
    }
    static func panelFor(_ h:WeaveWeftHost, search:Bool=false) -> NSWindow {
        let before=Set(NSApp.windows.map(ObjectIdentifier.init))
        h.install(liveMonitoring:true) // Only creates a new, never ordered NSPanel & installs its callbacks.
        guard let panel=NSApp.windows.first(where:{!before.contains(ObjectIdentifier($0)) && String(describing:type(of:$0)).contains("WeaveWeftPanel")}) else { fatalError("no unordered panel") }
        panel.setFrame(CGRect(x:-9000,y:-9000,width:1440,height:search ? 256:208),display:false)
        panel.contentView?.layoutSubtreeIfNeeded()
        spin(0.65)
        return panel
    }
    static func key(_ char:String,_ code:UInt16,_ modifiers:NSEvent.ModifierFlags=[],_ panel:NSWindow) {
        let e=NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:modifiers,timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:panel.windowNumber,context:nil,characters:char,charactersIgnoringModifiers:char,isARepeat:false,keyCode:code)!
        panel.keyDown(with:e)
    }
    static func wheel(_ dx:Int32,_ dy:Int32)->NSEvent {
        NSEvent(cgEvent:CGEvent(scrollWheelEvent2Source:nil,units:.pixel,wheelCount:2,wheel1:dy,wheel2:dx,wheel3:0)!)!
    }
    static func main() {
        _=NSApplication.shared
        _=NSApp.setActivationPolicy(.prohibited)
        log(["scope":"unordered windows; NSEvent delivered only to their methods; no system event posting","screens":NSScreen.screens.map{ ["size":"\($0.frame.size)","safeTop":$0.safeAreaInsets.top]},"motion":NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,"transparency":NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency])
        let seed=dir.appendingPathComponent("test-safe.txt")
        let bytes=Data("WeavePivot/MT-17/fixture\n".utf8)
        try! bytes.write(to:seed)
        let texts=["固定玉扣","置顶常驻","短语三","短语四","短语五","短语六","短语七","织枢剪贴板\n取用试验"]
        var assets=texts.enumerated().map{ i,s in WeaveAsset(kind:.text, scopes:[.clipboardHistory],payloadLocation:.inlineText(s),contentFingerprint:"s\(i)",isPinned:i<2,createdAt:Date(timeIntervalSince1970:Double(i)),updatedAt:Date(timeIntervalSince1970:Double(i))) }
        let file=WeaveAsset(kind:.file,scopes:[.clipboardHistory],payloadLocation:.externalReference(bookmarkData:Data(),lastKnownPath:seed.path),contentFingerprint:"file",updatedAt:Date(timeIntervalSince1970:9))
        let photo=WeaveAsset(kind:.image,scopes:[.clipboardHistory],payloadLocation:.managedBlob(blobID:UUID(),fileExtension:"png"),plainText:"图像识别 4280",contentFingerprint:"photo",updatedAt:Date(timeIntervalSince1970:10))
        assets += [file,photo]
        let image=NSImage(size:NSSize(width:145,height:95),flipped:false){rect in
            NSColor(calibratedRed:0.12,green:0.38,blue:0.31,alpha:1).setFill();NSBezierPath(rect:rect).fill()
            ("测试 4280" as NSString).draw(in:rect.insetBy(dx:12,dy:30),withAttributes:[.font:NSFont.systemFont(ofSize:20),.foregroundColor:NSColor.white]);return true
        }
        func installHooks(_ h:WeaveWeftHost) {
            h.thumbnailProvider={ $0 == photo.id ? image:nil }
        }
        let h=host(assets,search:false);installHooks(h)
        let p=panelFor(h)
        check("MT-15 nonactivating unordered panel", !p.isVisible && !p.canBecomeKey && !p.canBecomeMain)
        snapshot(p,"weft-before-scroll")
        let hiddenX=WeaveWeftLayout.itemX(index:2,count:10,width:1440,size:.medium,scrollOffset:0,pinnedCount:2)
        func probeTransparent(_ x:CGFloat,_ y:CGFloat) {
            h.handlePointerSample(location:CGPoint(x:p.frame.minX+x,y:p.frame.maxY-y),insideIslandZone:true)
            let raw=try! Data(contentsOf:dir.appendingPathComponent("weft-before-scroll.png"))
            let bitmap=NSBitmapImageRep(data:raw)!
            let px=Int(x*2), py=Int(y*2)
            let alpha=bitmap.colorAt(x:px,y:py)?.alphaComponent ?? 1
            check("MT-15 transparent probe x\(Int(x)) y\(Int(y))", alpha == 0 && p.ignoresMouseEvents, "alpha \(alpha); ignoresMouseEvents \(p.ignoresMouseEvents)")
        }
        probeTransparent(hiddenX,75)
        probeTransparent(100,75)
        probeTransparent(1420,75)
        check("MT-16 ordered ten including two pinned",h.displayedItems.count == 10 && h.pinnedCount == 2 && h.displayedItems.prefix(2).allSatisfy(\.isPinned))
        p.sendEvent(wheel(295,0));spin(0.20)
        check("MT-16 horizontal NSEvent reaches original NSPanel",h.scrollOffset>0,"delta \(h.scrollOffset)")
        snapshot(p,"weft-after-scroll")
        h.handleCardClick(assets[0],shiftHeld:true);h.handleCardClick(assets[1],shiftHeld:true);spin(0.15)
        snapshot(p,"weft-two-selected")
        var merged=""
        h.onCopyText={merged=$0;return true}
        key("c",8,.command,p)
        check("MT-17 two selected and cmd-C through native key handler",h.selectedIDs.count==2 && merged==texts.prefix(2).joined(separator:"\n"))
        h.handleEscape()
        var quick:UUID?
        h.onQuickLook={quick=$0.id}
        h.setCardHovering(file,hovering:true)
        key(" ",49,[],p);spin(0.04)
        check("MT-17 hovered Space dispatch",quick==file.id)
        key("\u{8}",51,[],p);spin(0.05)
        check("MT-17 hovered Backspace hides external card preserving bytes",h.hiddenFromWeftIDs.contains(file.id) && !h.displayedItems.contains(where:{$0.id==file.id}) && (try? Data(contentsOf:seed))==bytes)
        key("z",6,.command,p);spin(0.05)
        check("MT-17 cmd-Z restores external card and bytes",!h.hiddenFromWeftIDs.contains(file.id) && h.displayedItems.contains(where:{$0.id==file.id}) && (try? Data(contentsOf:seed))==bytes)
        h.setCardHovering(file,hovering:false)
        let board=NSPasteboard.withUniqueName()
        defer {board.releaseGlobally()}
        board.writeObjects([seed as NSURL])
        let mock=DropFixture(board:board)!
        var dropped:[URL]=[]
        h.onDropExternalFiles={dropped=$0}
        let accepts=p.contentView!.draggingEntered(mock)
        let committed=p.contentView!.performDragOperation(mock);spin(0.05)
        check("MT-18 named pasteboard URL, actual NSView dragEntered/performDragOperation, synthetic external sender",accepts == .copy && committed && dropped.map(\.standardizedFileURL)==[seed.standardizedFileURL] && (try? Data(contentsOf:seed))==bytes)
        let point=CGPoint(x:p.frame.minX+720,y:p.frame.maxY-190)
        h.handlePointerSample(location:point,insideIslandZone:true)
        check("MT-15 transparent bottom-center ignores mouse events",p.ignoresMouseEvents)
        let top=WeaveWeftLayout.ropeY(x:285,width:1440)
        h.handlePointerSample(location:CGPoint(x:p.frame.minX+285,y:p.frame.maxY-(top+65)),insideIslandZone:true)
        log(["observation":"sampled rendered card after scroll","panelAccepts":!p.ignoresMouseEvents])
        let now=ProcessInfo.processInfo.systemUptime
        h.handlePointerSample(location:CGPoint(x:-9000,y:-12000),insideIslandZone:false)
        spin(0.13);let within=h.isRevealed
        while h.isRevealed && ProcessInfo.processInfo.systemUptime-now<0.50 {spin(0.005)}
        check("MT-15 exit debounce",within && !h.isRevealed,"elapsed \(Int((ProcessInfo.processInfo.systemUptime-now)*1000)) ms")
        h.shutDown()
        do {
            let edit=host(assets,search:false)
            var saved="", recognized:UUID?
            edit.onUpdateText={ _,s in saved=s }
            edit.onExtractOCR={asset in recognized=asset.id;return asset.ocrText}
            edit.handleCardLongPress(assets[7])
            check("MT-17 long-press text routes to populated editor",edit.editingAsset?.id==assets[7].id && edit.editingDraftText==texts[7])
            edit.editingDraftText="更改";edit.commitInlineEdit();spin(0.04)
            check("MT-17 inline editor commit",saved=="更改")
            edit.handleCardLongPress(photo);spin(0.05)
            check("MT-17 long-press image dispatch and feedback",recognized==photo.id && edit.copiedFeedbackByID[photo.id]=="capture.ocr.copied")
            var copied:[Bool]=[], opened:UUID?
            edit.onCopyAsset={ _,plain,_ in copied.append(plain);return .copiedOnly }
            edit.handleCardClick(assets[7],shiftHeld:false);spin(0.03)
            let feedback=edit.copiedFeedbackByID[assets[7].id]
            edit.handleCardPlainTextCopy(assets[7]);spin(0.03)
            check("MT-17 normal/option callback and feedback",copied == [false,true] && feedback=="clipboard.copied" && edit.copiedFeedbackByID[assets[7].id]=="clipboard.copiedPlainText")
            edit.onOpenInHub={opened=$0.id}
            edit.handleCardDoubleClick(assets[7])
            check("MT-17 double-click text invokes hub and collapses",opened==assets[7].id && !edit.isRevealed)
        }
        for test in [("织枢","\r",UInt16(36),NSEvent.ModifierFlags(),false),("zs","\r",36,.shift,true),("4280","1",18,.command,false)] {
            let s=host(assets,search:true);installHooks(s)
            let w=panelFor(s,search:true)
            s.searchQuery=test.0;spin(1.1)
            let wanted=test.0=="4280" ? photo.id:assets[7].id
            check("MT-19 inline match for "+test.0,s.displayedItems.map(\.id)==[wanted])
            if test.0=="4280" {
                snapshot(w,"weft-ocr-search")
                let filtered=host(assets,search:true);installHooks(filtered)
                filtered.searchQuery=test.0
                let fw=panelFor(filtered,search:true);snapshot(fw,"weft-ocr-filter-on-mount");filtered.shutDown()
            }
            var answer:(UUID,Bool,Bool)?
            s.onCopyAsset={a,plain,auto in answer=(a.id,plain,auto);return .copiedOnly}
            key(test.1,test.2,test.3,w);spin(0.21)
            check("MT-19 search key through NSPanel "+test.0,answer?.0==wanted && answer?.1==test.4 && answer?.2==true && !s.isRevealed)
            s.shutDown()
        }
        do {
            let s=host(assets,search:true);installHooks(s)
            let w=panelFor(s,search:true)
            var copiedIDs:[UUID]=[]
            s.onCopyAsset={a,_,_ in copiedIDs.append(a.id);return .copiedOnly}
            let expected=Array(s.displayedItems.reversed().prefix(9)).map(\.id)
            for n in 1...9 {key(String(n),UInt16(17+n),.command,w)}
            spin(0.09)
            check("MT-19 cmd 1 through 9 produce correct ranked callbacks",copiedIDs==expected,"count \(copiedIDs.count)")
            spin(0.15);s.shutDown()
        }
        do {
            let s=host(assets,search:true);let w=panelFor(s,search:true)
            s.searchQuery="zs";key("\u{1b}",53,[],w)
            check("MT-19 first Escape clears query",s.isSearchActive && s.isRevealed && s.searchQuery.isEmpty)
            key("\u{1b}",53,[],w)
            check("MT-19 second Escape closes",!s.isRevealed)
            s.shutDown()
        }
        do {
            let s=host(assets,search:true);let w=panelFor(s,search:true)
            s.setMistEnabled(true)
            for q in ["织枢","zs","4280"] {s.searchQuery=q;check("MT-21 masked search "+q,s.displayedItems.isEmpty)}
            s.searchQuery="";spin(0.35);snapshot(w,"weft-mist")
            s.shutDown()
        }
        do {
            let s=host(assets,search:false);installHooks(s);let w=panelFor(s)
            let pins=JadePinOverlayManager()
            pins.onHeldAssetIDsChanged={s.setHeldAssetIDs($0)}
            let initial=Set(NSApp.windows.map(ObjectIdentifier.init))
            pins.pin(assetID:photo.id,payload:.image(image),presentWindow:false)
            let pic=NSApp.windows.first{!initial.contains(ObjectIdentifier($0)) && String(describing:type(of:$0)).contains("JadePinnedWindow")}!
            let after=Set(NSApp.windows.map(ObjectIdentifier.init))
            pins.pin(assetID:assets[7].id,payload:.text(title:"文本",body:texts[7],onCopy:{_ in}),presentWindow:false)
            let note=NSApp.windows.first{!after.contains(ObjectIdentifier($0)) && String(describing:type(of:$0)).contains("JadePinnedWindow")}!
            check("MT-20 two unordered real pinned panels and two ghost IDs",pins.count==2 && s.heldAssetIDs==[photo.id,assets[7].id] && !pic.isVisible && !note.isVisible && pic.level == .floating && note.level == .floating)
            spin(0.18);snapshot(w,"weft-pinned-ghost");snapshot(note,"pinned-text");snapshot(pic,"pinned-image")
            let old=pic.alphaValue
            pic.scrollWheel(with:wheel(0,-18))
            check("MT-20 image scroll wheel changes opacity",pic.alphaValue<old && pic.alphaValue>=0.25,"\(old) -> \(pic.alphaValue)")
            key("\u{1b}",53,[],pic);key("\u{1b}",53,[],note)
            check("MT-20 Escape closes both panels and clears ghost IDs",pins.count==0 && s.heldAssetIDs.isEmpty)
            s.shutDown()
        }
        let notch=IslandScreenTop(displayID:1,screenFrame:CGRect(x:0,y:0,width:1512,height:982),visibleFrame:CGRect(x:0,y:0,width:1512,height:950),safeAreaTop:32,auxLeft:CGRect(x:0,y:950,width:664,height:32),auxRight:CGRect(x:848,y:950,width:664,height:32))
        let plain=IslandScreenTop(displayID:2,screenFrame:CGRect(x:1512,y:0,width:1920,height:1080),visibleFrame:CGRect(x:1512,y:0,width:1920,height:1056),safeAreaTop:0,auxLeft:nil,auxRight:nil,backingScale:1)
        for (name,screen) in [("notch",notch),("external",plain)] {
            let g=IslandLayoutEngine.layout(state:.dormant,on:screen)!
            log(["layout":name,"mode":g.mode.rawValue,"width":g.islandRect.width,"height":g.islandRect.height,"top":g.panelFrame.maxY,"visibleTop":screen.visibleFrame.maxY,"midX":g.islandRect.midX])
            for (stage,rim,phase,intensity,rm,rt) in [("default",true,0.0,0.0,false,false),("hidden",false,0,0,false,false),("flash",true,0.5,1.0,false,false),("reduced",true,0.5,1.0,true,false),("opaque",true,0.5,1.0,false,true)] {
                let sh=NotchIslandShape(midX:g.islandRect.midX,width:g.islandRect.width,height:g.islandRect.height,earRadius:g.earRadius,bottomRadius:g.bottomRadius,isNotchFused:g.mode == .notchFused)
                let view=IslandObsidianSurface(shape:sh,bloomAmount:0,safeAreaTop:g.safeAreaTop,canvasHeight:90,showSheen:false,showDormantGoldRim:rim,goldShimmerPhase:phase,goldShimmerIntensity:intensity,reduceMotion:rm,reduceTransparency:rt).frame(width:g.panelFrame.width,height:90).environment(\.colorScheme,.dark)
                let render=ImageRenderer(content:view);render.scale=2
                if let cg=render.cgImage {try! NSBitmapImageRep(cgImage:cg).representation(using:.png,properties:[:])!.write(to:dir.appendingPathComponent("island-\(name)-\(stage).png"))}
            }
            if name=="external" {check("MT-26 synthetic no-notch screen falls back below menu bar",g.mode == .detachedCapsule && g.panelFrame.maxY < screen.visibleFrame.maxY)}
        }
        spin(0.3)
        check("No visible probe-owned windows at completion",NSApp.windows.allSatisfy{!$0.isVisible})
        log(["total":checks,"passed":checks-failures,"failed":failures])
    }
}
