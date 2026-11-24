import AppKit
import Foundation

let symbols: [String: String] = [
    "search": "magnifyingglass",
    "copy": "doc.on.doc",
    "paste": "doc.on.clipboard",
    "pin": "pin",
    "pinFill": "pin.fill",
    "trash": "trash",
    "camera": "camera",
    "region": "viewfinder",
    "window": "macwindow",
    "eye": "eye",
    "annotate": "pencil.tip",
    "ocr": "text.viewfinder",
    "archive": "archivebox",
    "zip": "doc.zipper",
    "extract": "arrow.down.to.line",
    "folder": "folder",
    "lock": "lock.fill",
    "doc": "doc.text",
    "import": "square.and.arrow.down",
    "export": "square.and.arrow.up",
    "reveal": "arrow.up.right.square",
    "link": "link",
    "play": "play.fill",
    "pause": "pause.fill",
    "stop": "stop.fill",
    "retry": "arrow.clockwise",
    "plus": "plus",
    "success": "checkmark.circle.fill",
    "check": "checkmark",
    "warning": "exclamationmark.triangle.fill",
    "settings": "gearshape",
    "history": "clock.arrow.circlepath",
    "grid": "square.grid.2x2",
    "list": "list.bullet",
    "keyboard": "keyboard",
    "shield": "shield.lefthalf.filled",
    "sparkles": "sparkles",
    "close": "xmark",
    "wifi": "wifi",
    "battery": "battery.100",
    "apple": "apple.logo",
    "photo": "photo",
    "code": "chevron.left.forwardslash.chevron.right",
    "display": "display",
    "slider": "slider.horizontal.3",
    "info": "info.circle.fill"
]

var out: [String: String] = [:]
let config = NSImage.SymbolConfiguration(pointSize: 44, weight: .medium)

for (key, name) in symbols {
    guard let base = NSImage(systemSymbolName: name, accessibilityDescription: nil)
        ?? NSImage(systemSymbolName: "circle", accessibilityDescription: nil),
          let sym = base.withSymbolConfiguration(config) else { continue }

    let size = NSSize(width: 64, height: 64)
    let canvas = NSImage(size: size)
    canvas.lockFocus()
    NSColor.clear.setFill()
    NSRect(origin: .zero, size: size).fill()

    let s = sym.size
    let scale = min(50.0 / max(s.width, 1), 50.0 / max(s.height, 1))
    let w = s.width * scale
    let h = s.height * scale
    let rect = NSRect(x: (64 - w) / 2, y: (64 - h) / 2, width: w, height: h)
    sym.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1.0)
    canvas.unlockFocus()

    if let tiff = canvas.tiffRepresentation,
       let rep = NSBitmapImageRep(data: tiff),
       let png = rep.representation(using: .png, properties: [:]) {
        out[key] = "data:image/png;base64," + png.base64EncodedString()
    }
}

let data = try JSONSerialization.data(withJSONObject: out, options: [.sortedKeys])
let outURL = URL(fileURLWithPath: "design/sources/prototypes/sf-symbols.json")
try data.write(to: outURL)
print("Exported \(out.count) native SF Symbols to \(outURL.path)")
