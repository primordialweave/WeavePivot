import AppKit
import WeavePivot

struct SilentHaptics: WeaveHapticsPerforming {
    @MainActor func perform(_ kind: WeaveHapticKind, reduceMotion: Bool) {}
}

@MainActor @main struct FocusProbe {
    static func emit(_ row: [String: Any]) throws {
        let data = try JSONSerialization.data(withJSONObject: row, options: [.sortedKeys])
        print(String(decoding: data, as: UTF8.self))
    }

    static func spin(_ seconds: Double) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    static func asset(_ index: Int, pinned: Bool = false) -> WeaveAsset {
        WeaveAsset(kind: .text, scopes: [.clipboardHistory],
                   payloadLocation: .inlineText("合成卡片 \(index)"),
                   contentFingerprint: "synthetic-\(index)", isPinned: pinned,
                   updatedAt: Date(timeIntervalSince1970: Double(index)))
    }

    static func fixture(_ assets: [WeaveAsset], search: Bool) -> (WeaveWeftHost, NSWindow) {
        let host = WeaveWeftHost(haptics: SilentHaptics())
        host.updateAssets(assets)
        host.reveal(openSearch: search, ignoreFullScreenCheck: true)
        let old = Set(NSApp.windows.map(ObjectIdentifier.init))
        host.install(liveMonitoring: true)
        let panel = NSApp.windows.first {
            !old.contains(ObjectIdentifier($0)) && String(describing: type(of: $0)).contains("WeaveWeftPanel")
        }!
        panel.setFrame(CGRect(x: -9000, y: -9000, width: 1440, height: search ? 256 : 208), display: false)
        panel.contentView?.layoutSubtreeIfNeeded()
        spin(0.65)
        precondition(!panel.isVisible && !panel.isKeyWindow)
        return (host,panel)
    }

    static func pointer(_ x: Int, _ y: Int, host: WeaveWeftHost, panel: NSWindow) {
        host.handlePointerSample(location: CGPoint(x: panel.frame.minX + CGFloat(x),
                                                  y: panel.frame.maxY - CGFloat(y)), insideIslandZone: true)
    }

    static func key(_ char: String, code: UInt16, flags: NSEvent.ModifierFlags = [], panel: NSWindow) {
        let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags,
                                     timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
                                     context: nil, characters: char, charactersIgnoringModifiers: char,
                                     isARepeat: false, keyCode: code)!
        panel.keyDown(with: event)
    }

    static func main() throws {
        _ = NSApplication.shared
        _ = NSApp.setActivationPolicy(.prohibited)
        let ten = (0..<10).map { asset($0, pinned: $0 < 2) }
        do {
            let (host, panel) = fixture(ten, search: false)
            defer { host.shutDown() }
            let view = panel.contentView!
            view.layoutSubtreeIfNeeded()
            let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
            view.cacheDisplay(in: view.bounds, to: rep)
            let scale = rep.pixelsWide / 1440
            var transparent = 0, accepts = 0, opaque = 0, opaqueAccepts = 0
            var examples: [[Int]] = []
            for y in stride(from: 32, through: 180, by: 4) {
                for x in stride(from: 4, through: 1436, by: 4) {
                    pointer(1420, 190, host: host, panel: panel) // Fresh entry, independent of exit hysteresis.
                    pointer(x, y, host: host, panel: panel)
                    let a = rep.colorAt(x: x*scale, y: y*scale)!.alphaComponent
                    if a == 0 {
                        transparent += 1
                        if !panel.ignoresMouseEvents {
                            accepts += 1
                            if examples.count < 15 { examples.append([x,y]) }
                        }
                    } else if a == 1 {
                        opaque += 1
                        if !panel.ignoresMouseEvents { opaqueAccepts += 1 }
                    }
                }
            }
            try emit(["test":"MT-15 entry grid, 10 text cards, 2 pinned, zero scroll","grid_points":38*359,
                      "fully_transparent":transparent,"transparent_receiving_mouse":accepts,"sample_points":examples,
                      "fully_opaque":opaque,"opaque_receiving_mouse":opaqueAccepts,"panel_visible":panel.isVisible,
                      "bitmap_width":rep.pixelsWide, "bitmap_height":rep.pixelsHigh,"row_orientation":"top-down"])
        }
        do {
            let item = asset(9)
            let (host,panel) = fixture([item], search: false)
            defer { host.shutDown() }
            var previews = 0
            host.onQuickLook = { target in if target.id == item.id { previews += 1 } }
            pointer(1420,75,host:host,panel:panel)
            let background = (!panel.canBecomeKey && panel.ignoresMouseEvents)
            pointer(720,75,host:host,panel:panel)
            let onCard = host.hoveredAssetID == item.id && panel.canBecomeKey && !panel.ignoresMouseEvents
            key(" ",code:49,panel:panel); spin(0.035)
            pointer(1420,75,host:host,panel:panel)
            let leaves = host.hoveredAssetID == nil && !panel.canBecomeKey && panel.ignoresMouseEvents
            pointer(720,75,host:host,panel:panel)
            key("\u{8}",code:51,panel:panel); spin(0.035)
            let removed = host.hiddenFromWeftIDs.contains(item.id) && host.displayedItems.isEmpty
            let keyAfterRemove = panel.canBecomeKey
            let hoveredAfterRemove = host.hoveredAssetID != nil
            key("z",code:6,flags:.command,panel:panel) // Explicit delivery to the panel, not a foreground routing test.
            spin(0.035)
            try emit(["test":"MT-17 passive hover from polled native view rectangles, one card",
                      "blank_releases":background,"card_is_target_and_key_eligible":onCard,"card_can_become_main":panel.canBecomeMain,
                      "space_preview_callbacks":previews,"leave_releases":leaves,
                      "last_card_removed":removed,"key_eligible_immediately_after_delete":keyAfterRemove,
                      "hover_target_immediately_after_delete":hoveredAfterRemove,
                      "explicitly_targeted_cmd_z_restores":host.displayedItems.map(\.id) == [item.id],
                      "panel_visible":panel.isVisible,"panel_actually_key":panel.isKeyWindow])
        }
        let codes: [UInt16] = [18,19,20,21,23,22,26,28,25]
        for rank in 1...9 {
            let (host,panel) = fixture(ten, search: true)
            var copied: [UUID] = []
            host.onCopyAsset = { a, _, _ in copied.append(a.id); return .copiedOnly }
            let expected = host.displayedItems[host.displayedItems.count-rank].id
            key(String(rank),code:codes[rank-1],flags:.command,panel:panel)
            spin(0.06)
            let first = copied == [expected]
            let after = host.scrollOffset
            var second = false
            if copied.isEmpty {
                key(String(rank),code:codes[rank-1],flags:.command,panel:panel); spin(0.06)
                second = copied == [expected]
            }
            spin(0.16)
            try emit(["test":"MT-19 independent fresh open","rank":rank,
                      "first_key_copied_target":first,"offset_after_first_key":after,
                      "second_key_copied_target":second,"callbacks_total":copied.count,
                      "eventual_collapse":!host.isRevealed])
            host.shutDown()
        }
    }
}
