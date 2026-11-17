import AppKit
import CaptureDomain
import Foundation

@MainActor
final class QuadrantFixtureView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        let halfWidth = bounds.width / 2; let halfHeight = bounds.height / 2
        NSColor.white.setFill(); CGRect(x: 0, y: halfHeight, width: halfWidth, height: halfHeight).fill()
        NSColor.black.setFill(); CGRect(x: halfWidth, y: halfHeight, width: halfWidth, height: halfHeight).fill()
        NSColor(calibratedRed: 1, green: 0, blue: 0, alpha: 1).setFill()
        CGRect(x: 0, y: 0, width: halfWidth, height: halfHeight).fill()
        NSColor(calibratedRed: 0, green: 0, blue: 1, alpha: 1).setFill()
        CGRect(x: halfWidth, y: 0, width: halfWidth, height: halfHeight).fill()
    }
}

@MainActor
enum CaptureNativeHarness {
    static func emit(_ record: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: record, options: [.sortedKeys]),
              let line = String(data: data, encoding: .utf8) else { return }
        print(line); fflush(stdout)
    }

    static func run(mainWindow: NSWindow, model: CaptureModel) async -> Bool {
        var passed = 0; var failed = 0
        func check(_ id: String, _ value: @autoclosure () -> Bool) {
            let ok = value(); ok ? (passed += 1) : (failed += 1)
            emit(["check": id, "status": ok ? "pass" : "fail"])
        }
        emit(["scope": "self-process synthetic window only; no desktop/other-process screenshot",
              "screenCapturePreflight": CGPreflightScreenCaptureAccess(),
              "permissionRequestCalled": false, "screenCount": NSScreen.screens.count,
              "os": ProcessInfo.processInfo.operatingSystemVersionString])
        check("native-main-window-visible", mainWindow.isVisible)
        check("native-main-accessible-title", mainWindow.title == L10n.text("capture.title"))
        model.beginRegion(); model.requestPermission()
        check("automatic-mode-blocks-manual-capture-and-prompt", model.session.phase == .idle && model.image == nil)
        var session = CaptureSession()
        session.begin(permissionGranted: false)
        check("synthetic-not-authorized-no-asset", session.phase == .permissionNeeded && !session.hasAsset)
        session.begin(permissionGranted: true); session.cancel()
        check("cancel-selection-no-asset", session.phase == .idle && !session.hasAsset)
        session.begin(permissionGranted: true); session.selectRegion()
        let stale = session.generation; session.cancel(); session.complete(generation: stale)
        check("late-image-completion-discarded", !session.hasAsset)

        let fixture = NSWindow(contentRect: CGRect(x: 200, y: 200, width: 128, height: 96),
                               styleMask: [.borderless], backing: .buffered, defer: false)
        fixture.isReleasedWhenClosed = false; fixture.hasShadow = false; fixture.isOpaque = true
        fixture.backgroundColor = .white; fixture.ignoresMouseEvents = true
        fixture.contentView = QuadrantFixtureView(frame: CGRect(x: 0, y: 0, width: 128, height: 96))
        fixture.orderFrontRegardless(); fixture.contentView?.display()
        defer { fixture.orderOut(nil); fixture.close(); model.cancel() }
        try? await Task.sleep(nanoseconds: 250_000_000)
        check("native-fixture-visible", fixture.isVisible)
        do {
            let start = ProcessInfo.processInfo.systemUptime
            let (image, scale) = try await CaptureService.captureFixture(fixture)
            let elapsed = ProcessInfo.processInfo.systemUptime - start
            emit(["captureSeconds": elapsed, "widthPixels": image.width, "heightPixels": image.height,
                  "filterPointPixelScale": scale, "fixtureWidthPoints": fixture.frame.width,
                  "fixtureHeightPoints": fixture.frame.height])
            check("self-window-pixel-dimensions", image.width == Int(128 * scale) && image.height == Int(96 * scale))
            // Full own-window capture first; top-left CGImage pixel crop avoids
            // assuming independent-window sourceRect's reference origin.
            let geometry = CaptureDisplayGeometry(id: 0, frame: CGRect(x: 0, y: 0, width: 128, height: 96), scale: scale)
            let selections: [(CGRect, String)] = [
                (CGRect(x: 8, y: 56, width: 32, height: 24), "white"),
                (CGRect(x: 80, y: 56, width: 32, height: 24), "black"),
                (CGRect(x: 8, y: 8, width: 32, height: 24), "red"),
                (CGRect(x: 80, y: 8, width: 32, height: 24), "blue")
            ]
            var exportCrop: CGImage?
            for (selection, expected) in selections {
                let region = try geometry.region(fromGlobal: selection)
                let pixelRect = CGRect(x: floor(region.sourceRect.minX * scale), y: floor(region.sourceRect.minY * scale),
                                       width: CGFloat(region.pixelWidth), height: CGFloat(region.pixelHeight))
                guard let crop = image.cropping(to: pixelRect) else { check("crop-\(expected)", false); continue }
                check("crop-size-\(expected)", crop.width == region.pixelWidth && crop.height == region.pixelHeight)
                check("crop-color-\(expected)", colorMatches(crop, expected: expected))
                if expected == "white" { exportCrop = crop }
            }
            guard let exportCrop else { throw CaptureService.Failure.encoding }
            let png = try CaptureService.png(exportCrop)
            let encoded = NSBitmapImageRep(data: png)
            check("cropped-png-pixel-dimensions", encoded?.pixelsWide == Int(32 * scale) && encoded?.pixelsHigh == Int(24 * scale))
            emit(["exportWidthPixels": exportCrop.width, "exportHeightPixels": exportCrop.height,
                  "exportSource": "verified-synthetic-white-region"])
            let board = NSPasteboard.withUniqueName(); defer { board.releaseGlobally() }
            check("copy-png-to-named-board", board.setData(png, forType: .png) && board.data(forType: .png) == png)
            let ownDirectory = FileManager.default.temporaryDirectory.appendingPathComponent("WeavePivotCaptureFixture-" + UUID().uuidString)
            try FileManager.default.createDirectory(at: ownDirectory, withIntermediateDirectories: false)
            defer { try? FileManager.default.removeItem(at: ownDirectory) }
            let url = ownDirectory.appendingPathComponent("fixture.png")
            try png.write(to: url, options: .atomic)
            check("save-synthetic-png-round-trip", tryRead(url) == png)
            try FileManager.default.removeItem(at: url)
            check("owned-synthetic-file-cleared", !FileManager.default.fileExists(atPath: url.path))
        } catch {
            let cocoa = error as NSError
            emit(["selfProcessCapture": "failed", "errorDomain": cocoa.domain, "errorCode": cocoa.code])
            check("self-process-capture", false)
        }
        emit(["total": passed + failed, "passed": passed, "failed": failed, "skipped": 0])
        return failed == 0
    }

    private static func tryRead(_ url: URL) -> Data? { try? Data(contentsOf: url) }

    private static func colorMatches(_ image: CGImage, expected: String) -> Bool {
        let bitmap = NSBitmapImageRep(cgImage: image)
        guard let color = bitmap.colorAt(x: image.width / 2, y: image.height / 2)?.usingColorSpace(.deviceRGB) else { return false }
        let r = color.redComponent; let g = color.greenComponent; let b = color.blueComponent
        switch expected {
        case "white": return min(r, g, b) > 0.7
        case "black": return max(r, g, b) < 0.3
        case "red": return r > g + 0.3 && r > b + 0.3
        case "blue": return b > r + 0.3 && b > g + 0.3
        default: return false
        }
    }
}
