import AppKit
import FusionDomain
import SwiftUI

/// Draws the island views into PNG files without a window. These are offscreen
/// renders of PoC views on a synthetic backdrop, not screenshots of a running desktop.
@MainActor
enum OffscreenRenderer {
    static let screen = ScreenTop(
        displayID: 1, frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
        visibleFrame: CGRect(x: 0, y: 86, width: 1512, height: 863), safeAreaTop: 32,
        auxiliaryTopLeft: CGRect(x: 0, y: 950, width: 663.5, height: 32),
        auxiliaryTopRight: CGRect(x: 848.5, y: 950, width: 663.5, height: 32))

    struct Job {
        var name: String
        var state: IslandState
        var bloom: CGFloat = 0
        var light = false
        var opaque = false
        var query: String?
        var mist = false
        /// Body alone. Glyph and symbol edges rasterise with more noise than flat
        /// fills, so pixel comparisons only ever use outline renders.
        var outline = false
    }

    static func render(_ job: Job) -> NSBitmapImageRep? {
        guard let layout = FusionLayout.layout(job.state, on: screen) else { return nil }
        let model = IslandModel(layout: layout)
        model.context = IslandContext(state: job.state, keyboardActive: job.query != nil, holdsKey: job.query != nil)
        model.fixedBloom = job.bloom
        model.reduceTransparency = job.opaque
        model.contentHidden = job.outline
        model.mist = job.mist
        if let query = job.query {
            model.queryText = query
            model.hits = SearchEngine.search(query, in: SampleData.items, mist: job.mist)
        }
        model.resultText = T.s("已收入织台（模拟）", "Collected to Desk (simulated)")
        let backdrop = job.light
            ? LinearGradient(colors: [Color(white: 0.96), Color(red: 0.80, green: 0.90, blue: 0.87)], startPoint: .top, endPoint: .bottom)
            : LinearGradient(colors: [Color(red: 0.07, green: 0.16, blue: 0.14), Color(red: 0.10, green: 0.30, blue: 0.25)], startPoint: .top, endPoint: .bottom)
        let renderer = ImageRenderer(content: IslandRootView(model: model, actions: IslandActions()).background(backdrop))
        renderer.scale = 2
        guard let image = renderer.nsImage, let tiff = image.tiffRepresentation else { return nil }
        return NSBitmapImageRep(data: tiff)
    }

    /// Stored samples, read without colour conversion so an exact #000000 test is meaningful.
    static func pixel(_ bitmap: NSBitmapImageRep, _ x: Int, _ y: Int) -> [Int] {
        var samples = [Int](repeating: 0, count: max(bitmap.samplesPerPixel, 4))
        bitmap.getPixel(&samples, atX: x, y: y)
        return Array(samples.prefix(4))
    }

    struct Difference {
        var count = 0
        var largest = 0
        var minX = Int.max, maxX = -1, minY = Int.max, maxY = -1
    }

    /// Two renders of one job are not bit-identical: gradients are dithered with noise that
    /// changes between renders. Every comparison ignores differences up to this many units,
    /// and the run measures the real noise floor to prove the allowance is wide enough.
    static let noise = 2

    /// Pixels whose largest channel difference exceeds `tolerance`, inside `rows`.
    static func difference(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep, rows: Range<Int>, tolerance: Int = noise) -> Difference? {
        guard a.pixelsWide == b.pixelsWide, a.pixelsHigh == b.pixelsHigh else { return nil }
        var result = Difference()
        for y in rows {
            for x in 0..<a.pixelsWide {
                let delta = zip(pixel(a, x, y), pixel(b, x, y)).map { abs($0 - $1) }.max() ?? 0
                result.largest = max(result.largest, delta)
                guard delta > tolerance else { continue }
                result.count += 1
                result.minX = min(result.minX, x); result.maxX = max(result.maxX, x)
                result.minY = min(result.minY, y); result.maxY = max(result.maxY, y)
            }
        }
        return result
    }

    static func run(directory: String) -> Bool {
        let folder = URL(fileURLWithPath: directory, isDirectory: true)
        do { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) } catch { return false }
        var jobs = IslandState.allCases.map { Job(name: "state-\($0.rawValue)-dark", state: $0) }
        jobs.append(Job(name: "state-expanded-light", state: .expanded, light: true))
        jobs.append(Job(name: "bloom-100-light", state: .expanded, bloom: 1, light: true))
        jobs.append(Job(name: "bloom-050-light", state: .expanded, bloom: 0.5, light: true))
        jobs.append(Job(name: "bloom-020-light", state: .expanded, bloom: 0.2, light: true))
        jobs.append(Job(name: "bloom-100-dark", state: .expanded, bloom: 1))
        jobs.append(Job(name: "bloom-100-compact-light", state: .compact, bloom: 1, light: true))
        jobs.append(Job(name: "reduce-transparency-light", state: .expanded, light: true, opaque: true))
        jobs.append(Job(name: "search-compact-dark", state: .compact, query: ""))
        jobs.append(Job(name: "search-results-light", state: .expanded, light: true, query: "c"))
        jobs.append(Job(name: "search-results-mist-light", state: .expanded, light: true, query: "c", mist: true))
        let amounts = [20, 50, 100]
        func tone(_ light: Bool) -> String { light ? "light" : "dark" }
        func bloomName(_ amount: Int, _ light: Bool) -> String { "outline-bloom-\(String(format: "%03d", amount))-\(tone(light))" }
        for light in [true, false] {
            jobs.append(Job(name: "outline-settled-\(tone(light))", state: .expanded, light: light, outline: true))
            jobs.append(Job(name: "outline-opaque-\(tone(light))", state: .expanded, light: light, opaque: true, outline: true))
            for amount in amounts {
                jobs.append(Job(name: bloomName(amount, light), state: .expanded, bloom: CGFloat(amount) / 100, light: light, outline: true))
            }
        }

        var success = true
        var bitmaps: [String: NSBitmapImageRep] = [:]
        for job in jobs {
            guard let bitmap = render(job), let png = bitmap.representation(using: .png, properties: [:]) else {
                success = false
                emit(["render": job.name, "error": "render-failed"])
                continue
            }
            do { try png.write(to: folder.appendingPathComponent("\(job.name).png")) } catch { success = false }
            bitmaps[job.name] = bitmap
            emit(["render": job.name, "pixels": "\(bitmap.pixelsWide)x\(bitmap.pixelsHigh)"])
        }

        // Pixel checks on the renders. They bound what the views draw, not what a display shows.
        var passed = 0
        var failed = 0
        func check(_ id: String, _ condition: Bool, _ detail: [String: Any] = [:]) {
            condition ? (passed += 1) : (failed += 1)
            emit(["renderCheck": id, "status": condition ? "pass" : "fail"].merging(detail) { first, _ in first })
        }
        let neckRows = Int(screen.safeAreaTop * 2)
        // Control: measure how much one job differs from itself across renders. The allowance
        // used below must cover it, and the effects asserted below must be far larger.
        for name in ["outline-settled-light", "outline-settled-dark", bloomName(100, true)] {
            var floor = -1
            if let first = bitmaps[name], let job = jobs.first(where: { $0.name == name }) {
                floor = (0..<3).compactMap { _ in render(job).flatMap { difference(first, $0, rows: 0..<first.pixelsHigh) }?.largest }.max() ?? -1
            }
            check("render-noise-within-allowance-\(name)", floor >= 0 && floor <= noise, ["largestChannelDelta": floor, "allowance": noise])
        }
        // SIG-01: the bloom leaves the collar over the hardware notch untouched, spreads
        // below it, tightens as it settles, and never reaches the edge of the fixed canvas.
        for light in [true, false] {
            guard let settled = bitmaps["outline-settled-\(tone(light))"] else { check("outline-settled-\(tone(light))", false); continue }
            var spread: [Int] = []
            for amount in amounts {
                guard let bloomed = bitmaps[bloomName(amount, light)] else { check(bloomName(amount, light), false); continue }
                let collar = difference(bloomed, settled, rows: 0..<neckRows)
                check("collar-unchanged-\(amount)-\(tone(light))", collar?.count == 0, ["largestChannelDelta": collar?.largest ?? -1])
                let below = difference(bloomed, settled, rows: neckRows..<settled.pixelsHigh) ?? Difference()
                spread.append(below.count)
                let margin = min(below.minX, settled.pixelsWide - 1 - below.maxX, settled.pixelsHigh - 1 - below.maxY)
                check("bloom-inside-canvas-\(amount)-\(tone(light))", below.count > 0 && margin >= 4,
                      ["changedPixels": below.count, "nearestCanvasEdgePx": below.count > 0 ? margin : -1])
            }
            check("bloom-tightens-\(tone(light))", spread.count == amounts.count && spread == spread.sorted() && Set(spread).count == spread.count,
                  ["changedPixelsByAmount": spread])
        }
        // Reduce Transparency: an opaque body does not depend on the backdrop; the default one does.
        // The renderer quantises with content-dependent noise of one unit, so "same" allows 2.
        if let layout = FusionLayout.layout(.expanded, on: screen) {
            let rows = Int((layout.neckHeight + 60) * 2)..<Int((layout.neckHeight + 180) * 2)
            func interior(_ first: String, _ second: String) -> (least: Int, most: Int)? {
                guard let a = bitmaps[first], let b = bitmaps[second] else { return nil }
                var least = Int.max, most = 0
                for y in rows {
                    for x in Int((layout.islandRect.minX + 40) * 2)..<Int((layout.islandRect.maxX - 40) * 2) {
                        let delta = zip(pixel(a, x, y), pixel(b, x, y)).map { abs($0 - $1) }.max() ?? 0
                        least = min(least, delta)
                        most = max(most, delta)
                    }
                }
                return (least, most)
            }
            let opaque = interior("outline-opaque-light", "outline-opaque-dark")
            let glass = interior("outline-settled-light", "outline-settled-dark")
            check("opaque-body-ignores-backdrop", opaque.map { $0.most <= 2 } ?? false, ["largestChannelDelta": opaque?.most ?? -1])
            check("default-body-shows-backdrop", glass.map { $0.least >= 8 } ?? false, ["smallestChannelDelta": glass?.least ?? -1])
        }
        // ADR-015: at rest the body is optical black and nothing is drawn outside it.
        if let rest = bitmaps["state-dormant-dark"], let layout = FusionLayout.layout(.dormant, on: screen) {
            let body = layout.islandRect.insetBy(dx: 6, dy: 0)
            var black = true
            for y in 0..<Int((layout.islandRect.height - 6) * 2) {
                for x in Int(body.minX * 2)..<Int(body.maxX * 2) where pixel(rest, x, y) != [0, 0, 0, 255] { black = false }
            }
            check("dormant-body-is-pure-black", black)
            check("dormant-draws-nothing-outside",
                  pixel(rest, Int(layout.islandRect.midX * 2), Int((layout.islandRect.height + 2) * 2)) != [0, 0, 0, 255]
                  && pixel(rest, Int((layout.islandRect.minX - 2) * 2), 4) != [0, 0, 0, 255])
        }
        // Every state keeps optical black across the camera cutout, content included.
        for state in IslandState.allCases {
            guard let bitmap = bitmaps["state-\(state.rawValue)-dark"], let layout = FusionLayout.layout(state, on: screen),
                  let gap = layout.cameraExclusion else { check("camera-cutout-black-\(state.rawValue)", false); continue }
            // At rest the body is the cutout, so its own rounded bottom corners are left out.
            let inset = layout.islandRect.height <= gap.height ? layout.bottomRadius + 1 : 2
            var black = true
            for y in 0..<Int((gap.height - 2) * 2) {
                for x in Int((gap.minX + inset) * 2)..<Int((gap.maxX - inset) * 2) where pixel(bitmap, x, y) != [0, 0, 0, 255] { black = false }
            }
            check("camera-cutout-black-\(state.rawValue)", black)
        }
        // SIG-03 mist: redaction must change far more than rasterisation noise does.
        if let plain = bitmaps["search-results-light"], let mist = bitmaps["search-results-mist-light"] {
            let changed = difference(plain, mist, rows: neckRows..<plain.pixelsHigh, tolerance: 64)?.count ?? 0
            check("mist-render-redacts-rows", changed > 500, ["changedPixels": changed])
        }
        emit(["renderChecks": passed + failed, "passed": passed, "failed": failed, "renders": bitmaps.count])
        return success && failed == 0
    }
}
