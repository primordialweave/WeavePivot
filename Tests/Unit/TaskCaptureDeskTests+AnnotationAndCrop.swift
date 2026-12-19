import AppKit
@preconcurrency import AVFoundation
import CoreMedia
import ImageIO
import CoreGraphics
import Foundation
import os
import SQLite3
import SwiftUI
import UniformTypeIdentifiers
import XCTest
@testable import WeavePluginKit
@testable import WeaveKernelCore
@testable import WeaveServices
@testable import WeaveFlowEngine
@testable import WeaveDesignSystem
@testable import WeaveMediaUI
@testable import WeaveCapturePlugin
@testable import WeaveClipboardPlugin
@testable import WeaveDeskPlugin
@testable import WeaveFlowPlugin

extension TaskCaptureDeskTests {
    /// Regression for circular optical Spotlight (matching Magnifier ring) and borderless direct-in-rectangle canvas text editor (`CAP-P1-04`).
    @MainActor
    func testCircularSpotlightGeometryRenderingResizeAndBorderlessTextEditor() throws {
        // 1. Bright uniform 300×200 canvas to inspect circular even-odd dimming cutout
        let w = 300, h = 200
        let cs = CGColorSpaceCreateDeviceRGB()
        let ctx = try XCTUnwrap(CGContext(
            data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        ctx.setFillColor(CGColor(red: 0.92, green: 0.94, blue: 0.93, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        let brightCanvas = try XCTUnwrap(ctx.makeImage())

        // Single-click circular spotlight stamps a centered circle
        let clickSpot = CaptureAnnotationItem(
            tool: .spotlight,
            startNormalized: CGPoint(x: 0.5, y: 0.5),
            endNormalized: CGPoint(x: 0.5, y: 0.5),
            strokeHex: 0x67D0B1,
            lineWidthScale: 1.2
        )
        let geom = clickSpot.spotlightCircle(in: CGSize(width: w, height: h))
        XCTAssertEqual(geom.center.x, 150, accuracy: 0.5)
        XCTAssertEqual(geom.center.y, 100, accuracy: 0.5)
        XCTAssertGreaterThan(geom.radius, 20)

        // Hit-test hits inside the circular beam and misses far outside
        XCTAssertTrue(clickSpot.hitTest(normalizedPoint: CGPoint(x: 0.5, y: 0.5)))
        XCTAssertFalse(clickSpot.hitTest(normalizedPoint: CGPoint(x: 0.08, y: 0.08)))

        // Resizing cardinal handle grows the circular spotlight smoothly
        let grownSpot = clickSpot.resized(handle: .middleRight, to: CGPoint(x: 0.78, y: 0.5), canvasAspectRatio: 1.5)
        let grownGeom = grownSpot.spotlightCircle(in: CGSize(width: w, height: h))
        XCTAssertGreaterThan(grownGeom.radius, geom.radius + 15)

        // Render circular spotlight: center stays bright, outer corner is dimmed
        var doc = CaptureAnnotationDocument()
        doc.append(clickSpot)
        let rendered = try XCTUnwrap(doc.render(onto: brightCanvas))
        let centerPx = try XCTUnwrap(CapturePrecisionInstrumentEngine.sampleRGBA(in: rendered, normalizedPoint: CGPoint(x: 0.5, y: 0.5)))
        let cornerPx = try XCTUnwrap(CapturePrecisionInstrumentEngine.sampleRGBA(in: rendered, normalizedPoint: CGPoint(x: 0.06, y: 0.06)))
        XCTAssertGreaterThan(Int(centerPx.green), 220, "Spotlight circular interior must remain bright")
        XCTAssertLessThan(Int(cornerPx.green), 140, "Area outside circular spotlight must be dimmed")

        // 2. Borderless inline canvas text editor view instantiates with zero background / zero focus ring
        var draft = "测试直输"
        let editor = JadeCanvasInlineTextEditor(
            text: Binding(get: { draft }, set: { draft = $0 }),
            fontSize: 18,
            textColor: .white,
            castsShadow: true,
            onCommit: {},
            onCancelOrCommit: {}
        )
        let host = NSHostingView(rootView: editor.frame(width: 140, height: 32))
        host.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(host.fittingSize.width, 0)
    }

    /// Offscreen layout & visual regression for the refactored Capture Hub (Left Recent Captures Rail + Bottom Horizontal Annotation Dock).
    @MainActor
    func testCaptureHubSwappedLayoutRendersLightDarkOpaqueAndCompact() async throws {
        let blobStore = try ManagedBlobStore(mode: .memoryOnly)
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobStore)
        let deskStore = DeskStore(
            repository: repo,
            taskEngine: TaskEngine(),
            thumbnailService: ThumbnailService(mode: .memoryOnly)
        )

        // Seed 3 realistic synthetic captures with thumbnails so both left vertical gallery & center canvas render richly
        let colors: [(CGFloat, CGFloat, CGFloat, String, String)] = [
            (0.11, 0.14, 0.15, "com.apple.Terminal", "Terminal · 终端"),
            (0.92, 0.96, 0.94, "com.apple.Safari", "Safari · 浏览器"),
            (0.16, 0.22, 0.26, "com.apple.TextEdit", "TextEdit · 文本编辑")
        ]
        var seededImages: [UUID: CGImage] = [:]
        for (idx, spec) in colors.enumerated() {
            let cs = CGColorSpaceCreateDeviceRGB()
            let ctx = try XCTUnwrap(CGContext(
                data: nil, width: 640, height: 420, bitsPerComponent: 8, bytesPerRow: 640 * 4,
                space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            ctx.setFillColor(CGColor(red: spec.0, green: spec.1, blue: spec.2, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: 640, height: 420))
            ctx.setFillColor(CGColor(red: 0.40, green: 0.82, blue: 0.69, alpha: 0.95))
            ctx.fill(CGRect(x: 44, y: 310, width: 220, height: 44))
            ctx.setFillColor(CGColor(red: 0.88, green: 0.93, blue: 0.91, alpha: 0.85))
            ctx.fill(CGRect(x: 44, y: 240, width: 420, height: 22))
            ctx.fill(CGRect(x: 44, y: 196, width: 340, height: 22))
            let cg = try XCTUnwrap(ctx.makeImage())
            let png = try SystemScreenCaptureBroker.encodeImage(from: cg, format: .png)
            let blobID = UUID()
            _ = try await blobStore.writeBlob(id: blobID, data: png, fileExtension: "png")
            let asset = WeaveAsset(
                kind: .image,
                scopes: [.deskResident, .captureHistory],
                payloadLocation: .managedBlob(blobID: blobID, fileExtension: "png"),
                contentFingerprint: "capture-png:cap-hub-visual-\(idx)-\(UUID().uuidString)",
                sourceBundleID: spec.3,
                byteCount: Int64(png.count),
                tags: ["capture"]
            )
            _ = try await repo.upsert(asset, title: spec.4, searchText: spec.4)
            seededImages[asset.id] = cg
        }
        await deskStore.reload()
        for item in deskStore.captureItems {
            deskStore.ensureThumbnail(for: item)
        }
        try? await Task.sleep(for: .milliseconds(160))
        XCTAssertEqual(deskStore.captureItems.count, 3)

        let localize: (String) -> String = { key in
            switch key {
            case "shortcut.action.captureRegion": "发起区域截图"
            case "capture.scroll.short": "滚动长图"
            case "capture.filmstrip.title": "最近截图"
            case "capture.sidebar.title": "截图"
            case "detail.section.info": "详细信息"
            case "detail.field.name": "名称"
            case "detail.field.type": "类型"
            case "detail.field.size": "大小"
            case "detail.field.source": "来源"
            case "detail.field.time": "时间"
            case "capture.action.copy": "复制"
            case "capture.action.pin": "贴屏"
            case "capture.action.ocr": "提字"
            case "component.asset.removeReference": "移除引用"
            case "capture.redact.sectionTitle": "智能脱敏"
            case "capture.frame.sectionTitle": "宋瓷装裱"
            case "capture.vision.sectionTitle": "视觉识别"
            case "capture.phase3.sectionTitle": "合成与快录"
            case "gallery.base.collapsed": "已收起"
            case "gallery.base.expanded": "已展开"
            default: key
            }
        }

        let proofDir = ProcessInfo.processInfo.environment["CAPTURE_HUB_PROOF_DIR"]
        let cases: [(name: String, size: CGSize, dark: Bool, opaque: Bool)] = [
            ("capture-hub-light-1220x780", CGSize(width: 1220, height: 780), false, false),
            ("capture-hub-dark-1220x780", CGSize(width: 1220, height: 780), true, false),
            ("capture-hub-dark-opaque-1220x780", CGSize(width: 1220, height: 780), true, true),
            ("capture-hub-compact-860x580", CGSize(width: 860, height: 580), false, false)
        ]

        for entry in cases {
            let prefs = AppearancePreferences(
                themeMode: entry.dark ? .obsidianDark : .celadonLight,
                backdropStyle: .landscape,
                surfaceTranslucency: entry.opaque ? .solid : .warm
            )
            JadeAppearanceRuntime.shared.sync(preferences: prefs, systemIsDark: entry.dark)
            let root = ZStack {
                JadeWallpaper()
                CaptureHubView(
                    deskStore: deskStore,
                    permissionState: .granted,
                    localize: localize,
                    onStartCapture: {},
                    onLoadProject: { asset in
                        guard let cg = seededImages[asset.id] else { return nil }
                        return CaptureLoadedProject(
                            assetID: asset.id,
                            originalImage: cg,
                            document: CaptureAnnotationDocument(),
                            hasSavedEdits: false,
                            currentFormat: .png
                        )
                    }
                )
                .padding(10)
            }
            .environment(\.jadeAppearance, prefs)
            .environment(\.colorScheme, entry.dark ? .dark : .light)
            .environment(\.jadeForceOpaqueFallback, entry.opaque)
            .frame(width: entry.size.width, height: entry.size.height)

            let host = NSHostingView(rootView: root)
            host.appearance = NSAppearance(named: entry.dark ? .darkAqua : .aqua)
            host.frame = CGRect(origin: .zero, size: entry.size)
            host.layoutSubtreeIfNeeded()
            try? await Task.sleep(for: .milliseconds(120))
            host.layoutSubtreeIfNeeded()

            let rep: NSBitmapImageRep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            let cgOut: CGImage = try XCTUnwrap(rep.cgImage)
            XCTAssertGreaterThanOrEqual(cgOut.width, Int(entry.size.width))
            XCTAssertGreaterThanOrEqual(cgOut.height, Int(entry.size.height))

            if let proofDir, !proofDir.isEmpty {
                let outDir = URL(fileURLWithPath: proofDir, isDirectory: true)
                try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
                let png = try SystemScreenCaptureBroker.encodeImage(from: cgOut, format: .png)
                try png.write(to: outDir.appendingPathComponent("\(entry.name).png"), options: .atomic)
            }
        }
    }

    @MainActor
    func testCaptureViewportBoundsLongImageAndPreservesManualZoomWhenPanned() throws {
        let image = makeSolidCGImage(width: 720, height: 4800, r: 0.2, g: 0.45, b: 0.65)
        let content = Color.clear
        let scroll = AssetImageScrollView(content: content)
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 400, height: 280),
            styleMask: [.borderless], backing: .buffered, defer: false
        )
        window.contentView = scroll
        defer { window.orderOut(nil) }

        func update(fitRequest: Int, zoomRequest: AssetImageZoomRequest? = nil) {
            scroll.update(
                image: image, content: content, textSelectionEnabled: false, fitRequest: fitRequest,
                zoomRequest: zoomRequest, zoomRelativeToFit: true, showsMounting: false, showsScrollers: false
            )
        }

        update(fitRequest: 0)
        scroll.layoutSubtreeIfNeeded()
        let document = try XCTUnwrap(scroll.documentView)
        let fitScale = scroll.magnification
        XCTAssertFalse(scroll.hasHorizontalScroller)
        XCTAssertFalse(scroll.hasVerticalScroller)
        XCTAssertLessThan(fitScale, 1)
        XCTAssertEqual(document.frame.height, 1600, accuracy: 0.001)
        XCTAssertEqual(document.frame.width / document.frame.height, 720.0 / 4800.0, accuracy: 0.001)
        XCTAssertLessThanOrEqual(document.frame.height, scroll.contentView.bounds.height)

        let request = AssetImageZoomRequest(scale: 2, revision: 1)
        update(fitRequest: 0, zoomRequest: request)
        XCTAssertEqual(scroll.magnification, 2 * fitScale, accuracy: 0.001)
        let clip = scroll.contentView
        XCTAssertGreaterThan(document.frame.height, clip.bounds.height)
        let originalOrigin = clip.bounds.origin
        let panned = clip.constrainBoundsRect(CGRect(origin: CGPoint(x: 0, y: 120), size: clip.bounds.size))
        clip.scroll(to: panned.origin)
        scroll.reflectScrolledClipView(clip)
        XCTAssertGreaterThan(abs(clip.bounds.minY - originalOrigin.y), 40)
        let pannedOrigin = clip.bounds.origin

        update(fitRequest: 0, zoomRequest: request)
        XCTAssertEqual(clip.bounds.origin, pannedOrigin)
        update(fitRequest: 1, zoomRequest: request)
        XCTAssertEqual(scroll.magnification, fitScale, accuracy: 0.001)
        XCTAssertLessThanOrEqual(document.frame.height, clip.bounds.height)
    }

    @MainActor
    func testCaptureViewportControlWheelZoomsBothWays() throws {
        let image = makeSolidCGImage(width: 1024, height: 2048, r: 0.2, g: 0.45, b: 0.65)
        let content = Color.clear
        let scroll = AssetImageScrollView(content: content)
        scroll.frame = CGRect(x: 0, y: 0, width: 400, height: 300)
        scroll.update(image: image, content: content, textSelectionEnabled: false, fitRequest: 0)
        scroll.layoutSubtreeIfNeeded()
        let fittedScale = scroll.magnification

        func controlWheel(_ delta: Int32) throws -> NSEvent {
            let event = try XCTUnwrap(CGEvent(
                scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: delta, wheel2: 0, wheel3: 0
            ))
            event.flags = .maskControl
            event.location = CGPoint(x: 200, y: 150)
            return try XCTUnwrap(NSEvent(cgEvent: event))
        }

        scroll.scrollWheel(with: try controlWheel(2))
        let enlarged = scroll.magnification
        XCTAssertGreaterThan(enlarged, fittedScale)
        scroll.scrollWheel(with: try controlWheel(-2))
        XCTAssertLessThan(scroll.magnification, enlarged)
        XCTAssertEqual(scroll.magnification, fittedScale, accuracy: 0.001)
    }

    @MainActor
    func testCaptureBrushWheelLetsControlZoomAndPrecisePanningThrough() throws {
        func wheel(
            units: CGScrollEventUnit, flags: CGEventFlags = [], momentum: Bool = false
        ) throws -> NSEvent {
            let event = try XCTUnwrap(CGEvent(
                scrollWheelEvent2Source: nil, units: units, wheelCount: 1, wheel1: 8, wheel2: 0, wheel3: 0
            ))
            event.flags = flags
            if momentum { event.setIntegerValueField(.scrollWheelEventMomentumPhase, value: 2) }
            return try XCTUnwrap(NSEvent(cgEvent: event))
        }

        let mouseScroll = try wheel(units: .line)
        XCTAssertFalse(mouseScroll.hasPreciseScrollingDeltas)
        XCTAssertGreaterThan(try XCTUnwrap(CaptureCanvasScrollWheelController.brushDelta(for: mouseScroll)), 0)

        let trackpadScroll = try wheel(units: .pixel)
        XCTAssertTrue(trackpadScroll.hasPreciseScrollingDeltas)
        XCTAssertNil(CaptureCanvasScrollWheelController.brushDelta(for: trackpadScroll))
        let optionScroll = try wheel(units: .pixel, flags: .maskAlternate)
        XCTAssertGreaterThan(try XCTUnwrap(CaptureCanvasScrollWheelController.brushDelta(for: optionScroll)), 0)

        XCTAssertNil(CaptureCanvasScrollWheelController.brushDelta(for: try wheel(units: .line, flags: .maskControl)))
        let controlAndOptionScroll = try wheel(units: .pixel, flags: [.maskControl, .maskAlternate])
        XCTAssertNil(CaptureCanvasScrollWheelController.brushDelta(for: controlAndOptionScroll))
        let momentumScroll = try wheel(units: .pixel, flags: .maskAlternate, momentum: true)
        XCTAssertFalse(momentumScroll.momentumPhase.isEmpty)
        XCTAssertNil(CaptureCanvasScrollWheelController.brushDelta(for: momentumScroll))
    }

    // MARK: - Screenshot Crop Geometry, Bitmap Cropping, Annotation Sync & State Machine

    func testCaptureCropGeometryNormalizationBoundsHandlesAndPixelRect() {
        // 1. Normalization, clamping, and minimum edge enforcement
        let clamped = CaptureCropGeometry.sanitized(CGRect(x: -0.25, y: 0.99, width: 0.01, height: 0.005))
        XCTAssertGreaterThanOrEqual(clamped.minX, 0)
        XCTAssertGreaterThanOrEqual(clamped.minY, 0)
        XCTAssertLessThanOrEqual(clamped.maxX, 1)
        XCTAssertLessThanOrEqual(clamped.maxY, 1)
        XCTAssertGreaterThanOrEqual(clamped.width, CaptureCropGeometry.minNormalizedEdge - 0.0001)
        XCTAssertGreaterThanOrEqual(clamped.height, CaptureCropGeometry.minNormalizedEdge - 0.0001)

        let oversized = CaptureCropGeometry.sanitized(CGRect(x: -0.5, y: -0.5, width: 2.0, height: 2.0))
        XCTAssertTrue(CaptureCropGeometry.isFullImage(oversized))

        // 2. All 8 handles resize accurately and respect minEdge & [0, 1] bounds
        let initial = CGRect(x: 0.2, y: 0.2, width: 0.5, height: 0.5)
        let movedTopLeft = CaptureCropGeometry.resized(initial, handle: .topLeft, to: CGPoint(x: 0.1, y: 0.15))
        XCTAssertEqual(movedTopLeft.minX, 0.1, accuracy: 0.001)
        XCTAssertEqual(movedTopLeft.minY, 0.15, accuracy: 0.001)
        XCTAssertEqual(movedTopLeft.maxX, 0.7, accuracy: 0.001)
        XCTAssertEqual(movedTopLeft.maxY, 0.7, accuracy: 0.001)

        let collapsedRight = CaptureCropGeometry.resized(initial, handle: .middleRight, to: CGPoint(x: 0.05, y: 0.5))
        XCTAssertEqual(collapsedRight.minX, 0.2, accuracy: 0.001)
        XCTAssertEqual(collapsedRight.width, CaptureCropGeometry.minNormalizedEdge, accuracy: 0.001)

        let lockedCorner = CaptureCropGeometry.resized(
            initial,
            handle: .bottomRight,
            to: CGPoint(x: 0.9, y: 0.6),
            aspectRatio: 1.0
        )
        XCTAssertEqual(lockedCorner.width, lockedCorner.height, accuracy: 0.002)

        for handle in CaptureCropHandle.allCases {
            let r = CaptureCropGeometry.resized(initial, handle: handle, to: CGPoint(x: 0.5, y: 0.5))
            XCTAssertGreaterThanOrEqual(r.width, CaptureCropGeometry.minNormalizedEdge - 0.0001)
            XCTAssertGreaterThanOrEqual(r.height, CaptureCropGeometry.minNormalizedEdge - 0.0001)
            XCTAssertGreaterThanOrEqual(r.minX, 0)
            XCTAssertLessThanOrEqual(r.maxX, 1)
            XCTAssertGreaterThanOrEqual(r.minY, 0)
            XCTAssertLessThanOrEqual(r.maxY, 1)
        }

        // 3. Translation preserves size and clamps cleanly to [0, 1]
        let shifted = CaptureCropGeometry.translated(initial, by: CGPoint(x: 0.8, y: -0.6))
        XCTAssertEqual(shifted.width, initial.width, accuracy: 0.0001)
        XCTAssertEqual(shifted.height, initial.height, accuracy: 0.0001)
        XCTAssertEqual(shifted.maxX, 1.0, accuracy: 0.0001)
        XCTAssertEqual(shifted.minY, 0.0, accuracy: 0.0001)

        // 4. Reverse marquee drag normalizes and enforces min edge
        let marquee = CaptureCropGeometry.rectFromDrag(
            start: CGPoint(x: 0.65, y: 0.75),
            current: CGPoint(x: 0.25, y: 0.35)
        )
        XCTAssertEqual(marquee.minX, 0.25, accuracy: 0.001)
        XCTAssertEqual(marquee.minY, 0.35, accuracy: 0.001)
        XCTAssertEqual(marquee.width, 0.40, accuracy: 0.001)
        XCTAssertEqual(marquee.height, 0.40, accuracy: 0.001)

        // 5. Pixel rect maps normalized crop to exact integer pixel dimensions
        let px = CaptureCropGeometry.pixelRect(
            for: CGRect(x: 0.25, y: 0.5, width: 0.5, height: 0.25),
            inImageWidth: 400,
            height: 200
        )
        XCTAssertEqual(Int(px.origin.x), 100)
        XCTAssertEqual(Int(px.origin.y), 100)
        XCTAssertEqual(Int(px.width), 200)
        XCTAssertEqual(Int(px.height), 50)
    }

    func testCaptureDocumentApplyCropBitmapDimensionsAnnotationsCompositeLayersAndUndoRedo() throws {
        // Build a 4-quadrant 400×200 synthetic CGImage in top-left visual coordinates:
        // Top-Left = Red, Top-Right = Green, Bottom-Left = Blue, Bottom-Right = Yellow
        let w = 400, h = 200
        let cs = CGColorSpaceCreateDeviceRGB()
        let ctx = try XCTUnwrap(CGContext(
            data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        // CoreGraphics origin is bottom-left: y in [100..200] is top half, y in [0..100] is bottom half
        ctx.setFillColor(CGColor(red: 0.90, green: 0.12, blue: 0.12, alpha: 1)) // Top-Left Red
        ctx.fill(CGRect(x: 0, y: 100, width: 200, height: 100))
        ctx.setFillColor(CGColor(red: 0.12, green: 0.85, blue: 0.20, alpha: 1)) // Top-Right Green
        ctx.fill(CGRect(x: 200, y: 100, width: 200, height: 100))
        ctx.setFillColor(CGColor(red: 0.14, green: 0.28, blue: 0.92, alpha: 1)) // Bottom-Left Blue
        ctx.fill(CGRect(x: 0, y: 0, width: 200, height: 100))
        ctx.setFillColor(CGColor(red: 0.94, green: 0.86, blue: 0.14, alpha: 1)) // Bottom-Right Yellow
        ctx.fill(CGRect(x: 200, y: 0, width: 200, height: 100))
        let baseImage = try XCTUnwrap(ctx.makeImage())

        // Create a small synthetic composite sticker
        let stickerCtx = try XCTUnwrap(CGContext(
            data: nil, width: 80, height: 80, bitsPerComponent: 8, bytesPerRow: 80 * 4,
            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        stickerCtx.setFillColor(CGColor(red: 0.4, green: 0.8, blue: 0.7, alpha: 1))
        stickerCtx.fill(CGRect(x: 0, y: 0, width: 80, height: 80))
        let stickerImage = try XCTUnwrap(stickerCtx.makeImage())

        var doc = CaptureAnnotationDocument()
        // Inside top-right quadrant [0.5..1.0, 0.0..0.5]
        let insideRect = CaptureAnnotationItem(
            tool: .rectangle,
            startNormalized: CGPoint(x: 0.60, y: 0.10),
            endNormalized: CGPoint(x: 0.90, y: 0.40)
        )
        // Completely outside top-right quadrant (in bottom-left)
        let outsideRect = CaptureAnnotationItem(
            tool: .rectangle,
            startNormalized: CGPoint(x: 0.05, y: 0.60),
            endNormalized: CGPoint(x: 0.30, y: 0.90)
        )
        // Straddling horizontal arrow from x=0.25 to x=0.75 at y=0.25
        let straddlingArrow = CaptureAnnotationItem(
            tool: .arrow,
            startNormalized: CGPoint(x: 0.25, y: 0.25),
            endNormalized: CGPoint(x: 0.75, y: 0.25)
        )
        // Inside composite image layer
        let composite = try XCTUnwrap(CaptureCompositeImageLayer.make(
            from: stickerImage,
            rectNormalized: CGRect(x: 0.55, y: 0.05, width: 0.20, height: 0.20)
        ))

        doc.append(insideRect)
        doc.append(outsideRect)
        doc.append(straddlingArrow)
        doc.appendCompositeImage(composite)

        // 1. Crop to top-right green quadrant: (0.5, 0.0, 0.5, 0.5) -> 200×100 px
        let applied1 = doc.applyCrop(CGRect(x: 0.5, y: 0.0, width: 0.5, height: 0.5))
        XCTAssertTrue(applied1)
        XCTAssertEqual(doc.items.count, 2, "Outside rect must be pruned, inside rect and straddling arrow kept")

        let remappedRect = try XCTUnwrap(doc.items.first(where: { $0.id == insideRect.id }))
        XCTAssertEqual(remappedRect.startNormalized.x, 0.20, accuracy: 0.002)
        XCTAssertEqual(remappedRect.startNormalized.y, 0.20, accuracy: 0.002)
        XCTAssertEqual(remappedRect.endNormalized.x, 0.80, accuracy: 0.002)
        XCTAssertEqual(remappedRect.endNormalized.y, 0.80, accuracy: 0.002)

        let clippedArrow = try XCTUnwrap(doc.items.first(where: { $0.id == straddlingArrow.id }))
        XCTAssertEqual(clippedArrow.startNormalized.x, 0.0, accuracy: 0.002)
        XCTAssertEqual(clippedArrow.endNormalized.x, 0.5, accuracy: 0.002)
        XCTAssertEqual(clippedArrow.startNormalized.y, 0.5, accuracy: 0.002)

        let remappedComposite = try XCTUnwrap(doc.compositeImages.first(where: { $0.id == composite.id }))
        XCTAssertEqual(remappedComposite.rectNormalized.minX, 0.10, accuracy: 0.002)
        XCTAssertEqual(remappedComposite.rectNormalized.minY, 0.10, accuracy: 0.002)
        XCTAssertEqual(remappedComposite.rectNormalized.width, 0.40, accuracy: 0.002)
        XCTAssertEqual(remappedComposite.rectNormalized.height, 0.40, accuracy: 0.002)

        // Real bitmap output dimensions and pixel verification (use transform-only to inspect untouched quadrant color)
        let croppedBase = try XCTUnwrap(CaptureAnnotationDocument.applyTransform(doc.transform, to: baseImage))
        XCTAssertEqual(croppedBase.width, 200)
        XCTAssertEqual(croppedBase.height, 100)
        let greenSample = try XCTUnwrap(CapturePrecisionInstrumentEngine.sampleRGBA(in: croppedBase, normalizedPoint: CGPoint(x: 0.5, y: 0.5)))
        XCTAssertGreaterThan(Int(greenSample.green), 180)
        XCTAssertLessThan(Int(greenSample.red), 60)

        let renderedCropped = try XCTUnwrap(doc.render(onto: baseImage))
        XCTAssertEqual(renderedCropped.width, 200)
        XCTAssertEqual(renderedCropped.height, 100)

        // 2. Nested second crop: top-left quarter of current cropped canvas -> 100×50 px
        let applied2 = doc.applyCrop(CGRect(x: 0.0, y: 0.0, width: 0.5, height: 0.5))
        XCTAssertTrue(applied2)
        let nestedCropped = try XCTUnwrap(doc.render(onto: baseImage))
        XCTAssertEqual(nestedCropped.width, 100)
        XCTAssertEqual(nestedCropped.height, 50)
        let composedCrop = try XCTUnwrap(doc.transform.cropRectNormalized)
        XCTAssertEqual(composedCrop.minX, 0.5, accuracy: 0.001)
        XCTAssertEqual(composedCrop.minY, 0.0, accuracy: 0.001)
        XCTAssertEqual(composedCrop.width, 0.25, accuracy: 0.001)
        XCTAssertEqual(composedCrop.height, 0.25, accuracy: 0.001)

        // 3. Undo/Redo atomically restores nested crop -> first crop -> original uncropped document
        XCTAssertTrue(doc.undo())
        let afterUndo1 = try XCTUnwrap(doc.render(onto: baseImage))
        XCTAssertEqual(afterUndo1.width, 200)
        XCTAssertEqual(afterUndo1.height, 100)

        XCTAssertTrue(doc.undo())
        XCTAssertEqual(doc.items.count, 3, "Undoing crop must restore previously pruned annotations")
        XCTAssertNil(doc.transform.cropRectNormalized)
        let afterUndo2 = try XCTUnwrap(doc.render(onto: baseImage))
        XCTAssertEqual(afterUndo2.width, 400)
        XCTAssertEqual(afterUndo2.height, 200)

        XCTAssertTrue(doc.redo())
        let afterRedo = try XCTUnwrap(doc.render(onto: baseImage))
        XCTAssertEqual(afterRedo.width, 200)
        XCTAssertEqual(afterRedo.height, 100)

        // 4. Orientation + crop composition: rotate 90° CW (400×200 -> 200×400), crop top half -> 200×200
        var rotatedDoc = CaptureAnnotationDocument()
        rotatedDoc.rotateClockwise90()
        XCTAssertTrue(rotatedDoc.applyCrop(CGRect(x: 0.0, y: 0.0, width: 1.0, height: 0.5)))
        let rotatedCropped = try XCTUnwrap(CaptureAnnotationDocument.applyTransform(rotatedDoc.transform, to: baseImage))
        XCTAssertEqual(rotatedCropped.width, 200)
        XCTAssertEqual(rotatedCropped.height, 200)
        // After 90° CW rotation, original Top-Left (Red) sits at Top-Right of rotated image,
        // and original Bottom-Left (Blue) sits at Top-Left of rotated image.
        let topRightAfterRot = try XCTUnwrap(CapturePrecisionInstrumentEngine.sampleRGBA(in: rotatedCropped, normalizedPoint: CGPoint(x: 0.75, y: 0.5)))
        XCTAssertGreaterThan(Int(topRightAfterRot.red), 180)
        XCTAssertLessThan(Int(topRightAfterRot.green), 60)

        // 5. Fold-cut + crop composition produces exact valid cropped dimensions
        var foldedDoc = CaptureAnnotationDocument()
        foldedDoc.appendFoldCut(CaptureFoldCut(axis: .horizontal, startFraction: 0.4, endFraction: 0.6))
        XCTAssertTrue(foldedDoc.applyCrop(CGRect(x: 0.0, y: 0.0, width: 0.5, height: 1.0)))
        let foldedCropped = try XCTUnwrap(foldedDoc.render(onto: baseImage))
        XCTAssertEqual(foldedCropped.width, 200)
        XCTAssertEqual(foldedCropped.height, 160)
    }

    @MainActor
    func testCaptureCropSessionAndInlineAnnotationStateTransitions() {
        // 1. Pure CaptureCropSessionState lifecycle
        var session = CaptureCropSessionState()
        XCTAssertFalse(session.isActive)
        XCTAssertFalse(session.canApply)

        session.begin()
        XCTAssertTrue(session.isActive)
        XCTAssertTrue(CaptureCropGeometry.isFullImage(session.draftRect))
        XCTAssertFalse(session.canApply, "Full-frame draft should not enable Apply until inset")

        session.updateDraft(CGRect(x: 0.1, y: 0.2, width: 0.6, height: 0.5))
        XCTAssertTrue(session.canApply)

        session.resetDraft()
        XCTAssertTrue(session.isActive)
        XCTAssertFalse(session.canApply)

        session.updateDraft(CGRect(x: 0.15, y: 0.15, width: 0.5, height: 0.5))
        session.cancel()
        XCTAssertFalse(session.isActive)
        XCTAssertTrue(CaptureCropGeometry.isFullImage(session.draftRect))

        var doc = CaptureAnnotationDocument()
        session.begin()
        session.updateDraft(CGRect(x: 0.2, y: 0.2, width: 0.6, height: 0.6))
        XCTAssertTrue(session.confirm(applyingTo: &doc))
        XCTAssertFalse(session.isActive)
        XCTAssertNotNil(doc.transform.cropRectNormalized)
        XCTAssertTrue(doc.canUndo)

        // 2. Inline annotation state & canvas overlay panel crop coordination
        let inlineState = CaptureInlineAnnotationState()
        let canvasPanel = CaptureInlineCanvasOverlayPanel(state: inlineState, localize: { $0 })
        defer { canvasPanel.orderOut(nil) }

        inlineState.activeTool = .arrow
        inlineState.beginCropping()
        XCTAssertTrue(inlineState.isCropping)
        XCTAssertNil(inlineState.activeTool)
        XCTAssertNil(inlineState.selectedItemID)
        XCTAssertTrue(inlineState.hasInteractiveToolOrEdits)

        let selection = CGRect(x: 200, y: 200, width: 600, height: 400)
        canvasPanel.updateSelectionFrame(selection)
        XCTAssertFalse(canvasPanel.ignoresMouseEvents)
        XCTAssertEqual(canvasPanel.frame.width, selection.width, accuracy: 1.0)
        XCTAssertEqual(canvasPanel.frame.height, selection.height, accuracy: 1.0)

        inlineState.cropSession.updateDraft(CGRect(x: 0.1, y: 0.1, width: 0.8, height: 0.8))
        XCTAssertTrue(inlineState.confirmCrop())
        XCTAssertFalse(inlineState.isCropping)
        XCTAssertNotNil(inlineState.document.transform.cropRectNormalized)
        XCTAssertTrue(inlineState.document.canUndo)

        inlineState.beginCropping()
        inlineState.cancelCrop()
        XCTAssertFalse(inlineState.isCropping)
    }

    /// Regression test covering brushed Seamless Erase (WYSIWYG live patch, final CoreGraphics circular inpainting,
    /// zero Y-flip, Smart Redact rect compatibility, crop remap) and circular Mosaic/Blur/Eraser brush sizing.
    func testBrushedSeamlessEraseInpaintingLivePatchAndBrushSizeScaling() throws {
        // 1. Tool circular-brush semantics & strictly increasing 4-preset brush diameters
        XCTAssertTrue(CaptureAnnotationTool.seamlessErase.usesCircularBrush(redactShape: .brush))
        XCTAssertTrue(CaptureAnnotationTool.seamlessErase.usesCircularBrush(redactShape: .rectangle))
        XCTAssertTrue(CaptureAnnotationTool.mosaic.usesCircularBrush(redactShape: .brush))
        XCTAssertFalse(CaptureAnnotationTool.mosaic.usesCircularBrush(redactShape: .rectangle))
        XCTAssertTrue(CaptureAnnotationTool.blur.usesCircularBrush(redactShape: .brush))
        XCTAssertFalse(CaptureAnnotationTool.blur.usesCircularBrush(redactShape: .rectangle))

        let presets: [CGFloat] = [0.65, 1.0, 1.55, 2.25]
        let diameters = presets.map {
            CaptureAnnotationDocument.redactionBrushDiameter(lineWidthScale: $0, canvasMinDimension: 600)
        }
        for i in 0..<(diameters.count - 1) {
            XCTAssertGreaterThan(diameters[i + 1], diameters[i] + 5.0, "Each circular brush preset must noticeably grow diameter")
        }

        // 2. Build a 320×200 test screenshot (CG bottom-left origin):
        //    - Top half (normalized y 0.0..0.5): bright light paper (245, 248, 246) with a dark bar at y=0.25
        //    - Bottom half (normalized y 0.5..1.0): dark slate (24, 28, 30) with a bright crimson bar at y=0.75
        let w = 320, h = 200
        let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let ctx = try XCTUnwrap(CGContext(
            data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        // Bottom half (CG y: 0..100 -> normalized y: 0.5..1.0)
        ctx.setFillColor(CGColor(srgbRed: 24.0 / 255.0, green: 28.0 / 255.0, blue: 30.0 / 255.0, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: 100))
        // Bright crimson stripe at normalized y=0.75 (CG y=46..54)
        ctx.setFillColor(CGColor(srgbRed: 0.90, green: 0.16, blue: 0.16, alpha: 1.0))
        ctx.fill(CGRect(x: 80, y: 46, width: 160, height: 8))

        // Top half (CG y: 100..200 -> normalized y: 0.0..0.5)
        ctx.setFillColor(CGColor(srgbRed: 245.0 / 255.0, green: 248.0 / 255.0, blue: 246.0 / 255.0, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 100, width: w, height: 100))
        // Dark text-like bar at normalized y=0.25 (CG y=146..154)
        ctx.setFillColor(CGColor(srgbRed: 0.08, green: 0.09, blue: 0.10, alpha: 1.0))
        ctx.fill(CGRect(x: 80, y: 146, width: 160, height: 8))

        let baseImage = try XCTUnwrap(ctx.makeImage())
        let beforeTopBar = try XCTUnwrap(CapturePrecisionInstrumentEngine.sampleRGBA(in: baseImage, normalizedPoint: CGPoint(x: 0.5, y: 0.25)))
        XCTAssertLessThan(Int(beforeTopBar.red), 35, "Sanity check: dark bar exists at top normalized y=0.25 before erasing")

        // 3. Live WYSIWYG ROI preview patch erases the dark bar cleanly into surrounding paper
        let strokePoints = [
            CGPoint(x: 0.24, y: 0.25),
            CGPoint(x: 0.50, y: 0.25),
            CGPoint(x: 0.76, y: 0.25)
        ]
        let livePatch = try XCTUnwrap(
            CaptureAnnotationDocument.renderLiveBrushedSeamlessErasePatch(
                from: baseImage,
                points: strokePoints,
                lineWidthScale: 1.0
            )
        )
        XCTAssertLessThan(livePatch.normalizedRect.height, 0.55, "Live preview patch should stay scoped to tight ROI")
        let liveCenter = try XCTUnwrap(
            CapturePrecisionInstrumentEngine.sampleRGBA(in: livePatch.image, normalizedPoint: CGPoint(x: 0.5, y: 0.5))
        )
        XCTAssertGreaterThan(Int(liveCenter.red), 225, "Live brushed erase preview must seamlessly infill paper color")
        XCTAssertGreaterThan(Int(liveCenter.green), 225)
        XCTAssertGreaterThan(Int(liveCenter.blue), 225)

        // 4. Final CoreGraphics brushed seamless erase + JSON round-trip + hit-test + crop remap
        let brushedErase = CaptureAnnotationItem(
            tool: .seamlessErase,
            startNormalized: strokePoints[0],
            endNormalized: strokePoints[2],
            lineWidthScale: 1.0,
            points: strokePoints
        )
        XCTAssertTrue(brushedErase.hitTest(normalizedPoint: CGPoint(x: 0.50, y: 0.25)))
        XCTAssertFalse(brushedErase.hitTest(normalizedPoint: CGPoint(x: 0.50, y: 0.75)))

        var doc = CaptureAnnotationDocument()
        doc.append(brushedErase)
        let json = try XCTUnwrap(doc.encodedJSON())
        let decoded = try XCTUnwrap(CaptureAnnotationDocument.decodeJSON(json))
        XCTAssertEqual(decoded.items.first?.points.count, 3)

        let rendered = try XCTUnwrap(decoded.render(onto: baseImage))
        let erasedCenter = try XCTUnwrap(CapturePrecisionInstrumentEngine.sampleRGBA(in: rendered, normalizedPoint: CGPoint(x: 0.5, y: 0.25)))
        let untouchedCrimson = try XCTUnwrap(CapturePrecisionInstrumentEngine.sampleRGBA(in: rendered, normalizedPoint: CGPoint(x: 0.5, y: 0.75)))
        XCTAssertGreaterThan(Int(erasedCenter.red), 225, "Brushed erase must dissolve the dark bar into surrounding paper")
        XCTAssertGreaterThan(Int(erasedCenter.green), 225)
        XCTAssertGreaterThan(Int(erasedCenter.blue), 225)
        XCTAssertGreaterThan(Int(untouchedCrimson.red), 200, "Bottom-half crimson stripe must remain untouched (proves zero Y-flip)")
        XCTAssertLessThan(Int(untouchedCrimson.green), 60)

        // Crop remap retains brushed seamless erase strokes
        let remapped = CaptureCropGeometry.remapItem(brushedErase, intoCrop: CGRect(x: 0.0, y: 0.0, width: 1.0, height: 0.5))
        XCTAssertEqual(remapped?.points.count, 3)

        // 5. Legacy rectangular seamlessErase (`points.isEmpty`, used by Smart Redact) stays 100% compatible
        var rectDoc = CaptureAnnotationDocument()
        rectDoc.append(
            CaptureAnnotationItem(
                tool: .seamlessErase,
                startNormalized: CGPoint(x: 0.23, y: 0.71),
                endNormalized: CGPoint(x: 0.77, y: 0.79)
            )
        )
        let rectRendered = try XCTUnwrap(rectDoc.render(onto: baseImage))
        let erasedBottom = try XCTUnwrap(CapturePrecisionInstrumentEngine.sampleRGBA(in: rectRendered, normalizedPoint: CGPoint(x: 0.5, y: 0.75)))
        XCTAssertLessThan(Int(erasedBottom.red), 55, "Rectangular Smart Redact seamlessErase must dissolve crimson into dark slate")
    }

    /// Offscreen visual regression for edited Capture Hub top bar (icon-only Save + Revert icon right of 100% actualSize).
    @MainActor
    func testCaptureHubEditedTopBarIconOnlySaveAndRevertNextToActualSizeRendersCleanly() async throws {
        let blobStore = try ManagedBlobStore(mode: .memoryOnly)
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobStore)
        let deskStore = DeskStore(
            repository: repo,
            taskEngine: TaskEngine(),
            thumbnailService: ThumbnailService(mode: .memoryOnly)
        )

        let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let ctx = try XCTUnwrap(CGContext(
            data: nil, width: 640, height: 420, bitsPerComponent: 8, bytesPerRow: 640 * 4,
            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        ctx.setFillColor(CGColor(srgbRed: 0.96, green: 0.98, blue: 0.97, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 640, height: 420))
        ctx.setFillColor(CGColor(srgbRed: 0.10, green: 0.15, blue: 0.14, alpha: 1))
        ctx.fill(CGRect(x: 60, y: 260, width: 320, height: 26))
        ctx.fill(CGRect(x: 60, y: 210, width: 420, height: 22))
        let cg = try XCTUnwrap(ctx.makeImage())
        let png = try SystemScreenCaptureBroker.encodeImage(from: cg, format: .png)
        let blobID = UUID()
        _ = try await blobStore.writeBlob(id: blobID, data: png, fileExtension: "png")
        let asset = WeaveAsset(
            kind: .image,
            scopes: [.deskResident, .captureHistory],
            payloadLocation: .managedBlob(blobID: blobID, fileExtension: "png"),
            contentFingerprint: "capture-png:edited-topbar-\(UUID().uuidString)",
            sourceBundleID: "com.apple.TextEdit",
            byteCount: Int64(png.count),
            tags: ["capture"]
        )
        _ = try await repo.upsert(asset, title: "Edited Capture", searchText: "Edited Capture")
        await deskStore.reload()

        var editedDoc = CaptureAnnotationDocument()
        editedDoc.append(
            CaptureAnnotationItem(
                tool: .rectangle,
                startNormalized: CGPoint(x: 0.15, y: 0.20),
                endNormalized: CGPoint(x: 0.65, y: 0.55),
                strokeHex: 0xD94F3D
            )
        )

        let proofDir = ProcessInfo.processInfo.environment["CAPTURE_HUB_PROOF_DIR"]
        for isDark in [false, true] {
            let prefs = AppearancePreferences(
                themeMode: isDark ? .obsidianDark : .celadonLight,
                backdropStyle: .landscape,
                surfaceTranslucency: .warm
            )
            JadeAppearanceRuntime.shared.sync(preferences: prefs, systemIsDark: isDark)
            let root = ZStack {
                JadeWallpaper()
                CaptureHubView(
                    deskStore: deskStore,
                    permissionState: .granted,
                    localize: { $0 },
                    onStartCapture: {},
                    onLoadProject: { loadedAsset in
                        CaptureLoadedProject(
                            assetID: loadedAsset.id,
                            originalImage: cg,
                            document: editedDoc,
                            hasSavedEdits: true,
                            currentFormat: .png
                        )
                    },
                    onSendToFlow: { _ in }
                )
                .padding(10)
            }
            .environment(\.jadeAppearance, prefs)
            .environment(\.colorScheme, isDark ? .dark : .light)
            .frame(width: 1220, height: 780)

            let host = NSHostingView(rootView: root)
            host.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
            host.frame = CGRect(x: 0, y: 0, width: 1220, height: 780)
            host.layoutSubtreeIfNeeded()
            try? await Task.sleep(for: .milliseconds(140))
            host.layoutSubtreeIfNeeded()

            let rep: NSBitmapImageRep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            let cgOut = try XCTUnwrap(rep.cgImage)
            XCTAssertGreaterThanOrEqual(cgOut.width, 1220)
            XCTAssertGreaterThanOrEqual(cgOut.height, 780)

            if let proofDir, !proofDir.isEmpty {
                let outDir = URL(fileURLWithPath: proofDir, isDirectory: true)
                try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
                let outPng = try SystemScreenCaptureBroker.encodeImage(from: cgOut, format: .png)
                try outPng.write(
                    to: outDir.appendingPathComponent(isDark ? "capture-hub-edited-topbar-dark.png" : "capture-hub-edited-topbar-light.png"),
                    options: .atomic
                )
            }
        }
    }

    /// Regression test verifying inline capture Copy / Return writes valid PNG to pasteboard,
    /// records into BOTH Recent Captures (`.captureHistory`) AND Clipboard History (`.clipboardHistory`)
    /// without auto-adding to Weave Desk (`.deskResident`), supports memory-only clipboard isolation,
    /// and promotes to `.deskResident` only when explicitly collected.
    @MainActor
    func testInlineCaptureCopyActionCopiesToPasteboardAndPersistsToCaptureHistory() async throws {
        let blobStore = try ManagedBlobStore(mode: .memoryOnly)
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobStore)
        let deskStore = DeskStore(
            repository: repo,
            taskEngine: TaskEngine(),
            thumbnailService: ThumbnailService(mode: .memoryOnly)
        )
        let testBoard = NSPasteboard(name: NSPasteboard.Name("com.weavepivot.test.capture-copy.\(UUID().uuidString)"))
        let clipboardStore = ClipboardStore(
            repository: repo,
            broker: PasteboardBroker(board: testBoard),
            settings: UserSettings(),
            thumbnailService: ThumbnailService(mode: .memoryOnly),
            autoOCRImages: false
        )

        let displayID: CGDirectDisplayID = 77
        let display = CaptureDisplayGeometry(
            displayID: displayID,
            framePoints: CGRect(x: 0, y: 0, width: 600, height: 400),
            backingScaleFactor: 2.0
        )

        // Synthetic 1200×800 frozen display frame
        let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let ctx = try XCTUnwrap(CGContext(
            data: nil, width: 1200, height: 800, bitsPerComponent: 8, bytesPerRow: 1200 * 4,
            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        ctx.setFillColor(CGColor(srgbRed: 0.22, green: 0.54, blue: 0.46, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: 1200, height: 800))
        let frozenCG = try XCTUnwrap(ctx.makeImage())

        var copiedPayloads: [(Data, Int, Int)] = []
        var historyAssets: [WeaveAsset] = []
        var collectedAssets: [WeaveAsset] = []

        let coordinator = CaptureCoordinator(
            repository: repo,
            taskEngine: TaskEngine(),
            permissionProvider: StubCapturePermissionProvider(state: .granted),
            capturer: StubRegionCapturer(),
            pasteboardWriter: { data, cg in
                copiedPayloads.append((data, cg.width, cg.height))
            },
            presentsOverlays: false
        )
        coordinator.autoIndexCapturesInBackground = false
        coordinator.filenameTemplate = "Still-{width}x{height}"
        coordinator.onCaptureHistoryRecorded = { asset, _ in
            historyAssets.append(asset)
        }
        coordinator.onAssetCollected = { asset, _ in
            collectedAssets.append(asset)
        }

        coordinator.installFrozenSnapshotForTesting(
            CaptureFrozenSnapshot(
                displays: [display],
                framesByDisplayID: [displayID: frozenCG],
                windowHints: []
            )
        )
        let rect = CGRect(x: 100, y: 80, width: 200, height: 120)
        coordinator.presentInlineAnnotationStage(globalRect: rect, windowID: nil, displays: [display])

        // 1. Copy / Return commits immediately: writes PNG + records in Recent Captures AND Clipboard (NOT Weave Desk)
        await coordinator.commitInlineCapture(action: .copy)
        XCTAssertEqual(copiedPayloads.count, 1, "Copy/Return must write image to pasteboard")
        XCTAssertEqual(copiedPayloads[0].1, 400)
        XCTAssertEqual(copiedPayloads[0].2, 240)
        XCTAssertTrue(copiedPayloads[0].0.starts(with: [0x89, 0x50, 0x4E, 0x47]))
        XCTAssertEqual(historyAssets.count, 1, "Copy/Return must record into Recent Captures & Clipboard")
        XCTAssertEqual(historyAssets[0].scopes, [.captureHistory, .clipboardHistory])
        XCTAssertEqual(historyAssets[0].preferredDisplayTitle, "Still-400x240.png")
        XCTAssertEqual(collectedAssets.count, 0, "Copy/Return must NOT auto-collect into Weave Desk")
        XCTAssertNotNil(coordinator.lastRecordedCaptureAssetID)
        XCTAssertNil(coordinator.lastCollectedAssetID)
        XCTAssertEqual(coordinator.session.phase, .idle)

        await deskStore.reload()
        await clipboardStore.reload()
        XCTAssertEqual(deskStore.captureItems.count, 1)
        XCTAssertEqual(deskStore.captureItems[0].scopes, [.captureHistory, .clipboardHistory])
        XCTAssertTrue(deskStore.captureItems[0].contentFingerprint.hasPrefix("capture-png:"))
        XCTAssertEqual(clipboardStore.items.count, 1, "Copy/Return must appear in Clipboard history")
        XCTAssertEqual(clipboardStore.items[0].id, deskStore.captureItems[0].id)
        XCTAssertEqual(clipboardStore.items[0].preferredDisplayTitle, "Still-400x240.png")
        XCTAssertEqual(deskStore.items.count, 0, "Weave Desk must remain empty after Copy/Return")
        XCTAssertEqual(deskStore.totalDeskCount, 0)

        // 2. Duplicate commit after dismissal is safely ignored (zero double-record)
        await coordinator.commitInlineCapture(action: .copy)
        XCTAssertEqual(copiedPayloads.count, 1)
        XCTAssertEqual(historyAssets.count, 1)
        XCTAssertEqual(collectedAssets.count, 0)

        // 3. Clearing clipboard history strips ONLY `.clipboardHistory` and preserves `.captureHistory` + owned blob
        let copiedCapture = try XCTUnwrap(deskStore.captureItems.first)
        XCTAssertFalse(copiedCapture.canDeleteOwnedBlobWhenClearingClipboard)
        try await repo.clearClipboardHistory()
        await clipboardStore.reload()
        await deskStore.reload()
        XCTAssertEqual(clipboardStore.items.count, 0)
        let surviving = try await repo.asset(id: copiedCapture.id, in: .captureHistory)
        XCTAssertEqual(surviving?.scopes, [.captureHistory])
        XCTAssertEqual(deskStore.captureItems.count, 1)

        // 4. Sending a `.captureHistory`-only screenshot to Flow resolves cleanly without requiring `.deskResident`
        let flowInputs = try await AssetPayloadReader.workflowInputs(
            selection: [copiedCapture.id],
            kind: .image,
            limit: 10,
            desk: repo,
            clipboard: nil,
            scopes: [copiedCapture.id: .captureHistory]
        )
        XCTAssertEqual(flowInputs.count, 1)
        XCTAssertEqual(flowInputs[0].asset.id, copiedCapture.id)
        XCTAssertEqual(flowInputs[0].scope, .captureHistory)

        // 5. Explicit promotion from Recent Captures (context menu / bottom-right Collect button) adds `.deskResident`
        let promoted = await deskStore.promoteCaptureToDesk(copiedCapture)
        XCTAssertEqual(promoted?.scopes, [.captureHistory, .deskResident])
        XCTAssertEqual(deskStore.items.count, 1)
        XCTAssertEqual(deskStore.totalDeskCount, 1)
        XCTAssertEqual(deskStore.captureItems.count, 1, "Promoting to Desk must not duplicate capture history rows")

        await deskStore.removeCaptures(ids: [copiedCapture.id])
        XCTAssertTrue(deskStore.captureItems.isEmpty)
        XCTAssertEqual(deskStore.items.first?.scopes, [.deskResident])
        var sharedAgain = try XCTUnwrap(deskStore.items.first)
        sharedAgain.scopes.insert(.captureHistory)
        _ = try await deskStore.repository.upsert(sharedAgain)
        await deskStore.reload()

        // 6. Removing from Desk strips only `.deskResident` and keeps the capture in Recent Captures
        await deskStore.removeAssets(ids: [copiedCapture.id])
        XCTAssertEqual(deskStore.items.count, 0)
        XCTAssertEqual(deskStore.captureItems.count, 1)
        XCTAssertEqual(deskStore.captureItems[0].scopes, [.captureHistory])

        // 7. Removing from Recent Captures deletes the `.captureHistory`-only screenshot cleanly
        await deskStore.removeCaptures(ids: [copiedCapture.id])
        XCTAssertEqual(deskStore.captureItems.count, 0)
        XCTAssertEqual(deskStore.items.count, 0)

        // 8. Memory-only clipboard isolation: desk repo keeps `.captureHistory` only while in-memory ClipboardStore receives `.clipboardHistory`
        let memoryClipboardRepo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: try ManagedBlobStore(mode: .memoryOnly))
        let memoryClipboardStore = ClipboardStore(
            repository: memoryClipboardRepo,
            broker: PasteboardBroker(board: NSPasteboard(name: NSPasteboard.Name("com.weavepivot.test.capture-mem.\(UUID().uuidString)"))),
            settings: UserSettings(),
            deskRepository: repo,
            thumbnailService: ThumbnailService(mode: .memoryOnly),
            autoOCRImages: false
        )
        var memoryCopyTask: Task<WeaveAsset?, Never>?
        coordinator.shouldIncludeClipboardScopeOnCopy = { false }
        coordinator.onCaptureHistoryRecorded = { asset, output in
            historyAssets.append(asset)
            memoryCopyTask = Task { @MainActor in
                await memoryClipboardStore.recordCapturedImageInClipboardHistory(
                    imageData: output.pngData,
                    fileExtension: output.format.fileExtension,
                    pixelWidth: output.region.pixelWidth,
                    pixelHeight: output.region.pixelHeight,
                    sourceBundleID: output.sourceBundleID,
                    filename: asset.customAlias
                )
            }
        }
        let memRect = CGRect(x: 20, y: 20, width: 120, height: 80)
        coordinator.installFrozenSnapshotForTesting(
            CaptureFrozenSnapshot(displays: [display], framesByDisplayID: [displayID: frozenCG], windowHints: [])
        )
        coordinator.presentInlineAnnotationStage(globalRect: memRect, windowID: nil, displays: [display])
        await coordinator.commitInlineCapture(action: .copy)
        let pendingMemoryCopy = try XCTUnwrap(memoryCopyTask)
        _ = await pendingMemoryCopy.value
        await deskStore.reload()
        await memoryClipboardStore.reload()
        XCTAssertEqual(deskStore.captureItems.count, 1)
        XCTAssertEqual(deskStore.captureItems[0].scopes, [.captureHistory])
        XCTAssertEqual(deskStore.items.count, 0)
        XCTAssertEqual(memoryClipboardStore.items.count, 1)
        XCTAssertEqual(memoryClipboardStore.items[0].scopes, [.clipboardHistory])
        XCTAssertEqual(memoryClipboardStore.items[0].preferredDisplayTitle, "Still-240x160.png")
        XCTAssertEqual(deskStore.captureItems[0].preferredDisplayTitle, "Still-240x160.png")

        // 9. Explicit Collect adds Desk ownership while preserving both default histories.
        coordinator.shouldIncludeClipboardScopeOnCopy = nil
        let collectRect = CGRect(x: 40, y: 40, width: 160, height: 100)
        coordinator.installFrozenSnapshotForTesting(
            CaptureFrozenSnapshot(displays: [display], framesByDisplayID: [displayID: frozenCG], windowHints: [])
        )
        coordinator.presentInlineAnnotationStage(globalRect: collectRect, windowID: nil, displays: [display])
        await coordinator.commitInlineCapture(action: .collectToDesk)
        XCTAssertEqual(collectedAssets.count, 1)
        XCTAssertEqual(collectedAssets[0].scopes, [.captureHistory, .clipboardHistory, .deskResident])
        XCTAssertEqual(collectedAssets[0].preferredDisplayTitle, "Still-320x200.png")
        XCTAssertEqual(coordinator.lastCollectedAssetID, collectedAssets[0].id)

        await deskStore.reload()
        XCTAssertEqual(deskStore.items.count, 1, "Toolbar Collect to Desk must add screenshot to Weave Desk")
        XCTAssertEqual(deskStore.totalDeskCount, 1)
        XCTAssertEqual(deskStore.captureItems.count, 2)
    }

    @MainActor
    func testLiveCaptureWindowSuspensionFollowsOwnWindowPreferenceAndPermission() async throws {
        let repository = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let permission = StubCapturePermissionProvider(state: .granted)
        let coordinator = CaptureCoordinator(
            repository: repository,
            permissionProvider: permission,
            capturer: StubRegionCapturer(),
            pasteboardWriter: { _, _ in },
            presentsOverlays: false
        )
        var suspensions = 0
        var restorations = 0
        coordinator.suspendWindowsForLiveCapture = {
            suspensions += 1
            return { restorations += 1 }
        }

        for includesOwnWindows in [false, true] {
            coordinator.includesOwnWindowsInScreenshots = includesOwnWindows
            for recordsVideo in [false, true] {
                let before = suspensions
                let phase = recordsVideo ? coordinator.beginQuickRecording() : coordinator.beginScrollingCapture()
                XCTAssertEqual(phase, .selecting)
                XCTAssertEqual(suspensions, before + (includesOwnWindows ? 0 : 1))
                coordinator.cancelOrDismiss()
                XCTAssertEqual(restorations, suspensions)
                coordinator.cancelOrDismiss()
                XCTAssertEqual(restorations, suspensions, "A dismissed session must not restore windows twice")
            }
        }

        permission.state = .denied
        coordinator.includesOwnWindowsInScreenshots = false
        let beforeDenied = suspensions
        XCTAssertEqual(coordinator.beginScrollingCapture(), .permissionRequired)
        coordinator.cancelOrDismiss()
        XCTAssertEqual(coordinator.beginQuickRecording(), .permissionRequired)
        coordinator.cancelOrDismiss()
        XCTAssertEqual(suspensions, beforeDenied, "Permission guidance must leave existing windows visible")
        await repository.close()
    }

    @MainActor
    func testFinishedScrollingCaptureCopiesAndKeepsTemplateNameInHistory() async throws {
        let repository = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        var copied: Data?
        var observedAsset: WeaveAsset?
        var observedOutput: CaptureOutput?
        let coordinator = CaptureCoordinator(
            repository: repository,
            taskEngine: TaskEngine(),
            permissionProvider: StubCapturePermissionProvider(state: .granted),
            capturer: StubRegionCapturer(),
            pasteboardWriter: { data, _ in copied = data },
            presentsOverlays: false
        )
        coordinator.autoIndexCapturesInBackground = false
        coordinator.filenameTemplate = "Long-{width}x{height}"
        coordinator.onCaptureHistoryRecorded = { asset, output in
            observedAsset = asset
            observedOutput = output
        }
        let image = makeSolidCGImage(width: 120, height: 240, r: 0.2, g: 0.4, b: 0.6)
        let rect = CGRect(x: 10, y: 20, width: 120, height: 240)
        var stitcher = CaptureScrollStitcher(direction: .vertical)
        XCTAssertEqual(stitcher.appendFrame(image), .seeded)
        coordinator.activeScrollingStitcher = stitcher
        coordinator.activeScrollingSourceBundleID = "org.example.Source"
        coordinator.activeScrollingRegion = CaptureRegion(
            displayID: 1, globalPointsRect: rect, displayLocalSourceRect: rect,
            pixelWidth: image.width, pixelHeight: image.height, backingScaleFactor: 1
        )

        coordinator.finishScrollingSession()
        let pending = try XCTUnwrap(coordinator.collectionTask)
        let published = await pending.value
        let asset = try XCTUnwrap(published)
        let output = try XCTUnwrap(observedOutput)

        XCTAssertEqual(copied, output.pngData)
        XCTAssertEqual(observedAsset?.id, asset.id)
        XCTAssertEqual(asset.scopes, [.captureHistory, .clipboardHistory])
        XCTAssertEqual(asset.preferredDisplayTitle, "Long-120x240.png")
        XCTAssertEqual(asset.sourceBundleID, "org.example.Source")
        XCTAssertNil(coordinator.activeScrollingSourceBundleID)
        XCTAssertNil(coordinator.lastCollectedAssetID)
    }

    @MainActor
    func testLegacyCaptureCopyWritesNamedPasteboardAndPreservesCaptureAfterHistoryClear() async throws {
        let repository = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let board = NSPasteboard(name: .init("com.weavepivot.test.capture-legacy-copy.\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        let recorded = expectation(description: "Legacy Copy records the completed image")
        let coordinator = CaptureCoordinator(
            repository: repository,
            permissionProvider: StubCapturePermissionProvider(state: .granted),
            capturer: StubRegionCapturer(),
            pasteboardWriter: { data, _ in
                board.prepareForNewContents(with: [.currentHostOnly])
                XCTAssertTrue(board.setData(data, forType: .png))
            },
            presentsOverlays: false
        )
        defer { coordinator.shutDown() }
        coordinator.autoIndexCapturesInBackground = false
        coordinator.onCaptureHistoryRecorded = { _, _ in recorded.fulfill() }
        let image = makeSolidCGImage(width: 96, height: 180, r: 0.2, g: 0.6, b: 0.4)
        let rect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let output = try SystemScreenCaptureBroker.finalizeOutput(
            cgImage: image,
            region: CaptureRegion(
                displayID: 1, globalPointsRect: rect, displayLocalSourceRect: rect,
                pixelWidth: image.width, pixelHeight: image.height, backingScaleFactor: 1
            ),
            options: CaptureOutputOptions()
        )
        coordinator.lastOutput = output
        coordinator.lastOriginalOutput = output

        coordinator.copyLastCapture()
        XCTAssertEqual(board.data(forType: .png), output.pngData)
        await fulfillment(of: [recorded], timeout: 2)
        let captures = try await repository.query(AssetQuery(scope: .captureHistory))
        let asset = try XCTUnwrap(captures.first)
        XCTAssertEqual(captures.count, 1)
        XCTAssertEqual(asset.scopes, [.captureHistory, .clipboardHistory])
        let desk = try await repository.query(AssetQuery(scope: .deskResident))
        XCTAssertTrue(desk.isEmpty)
        guard case .managedBlob(let blobID, let ext) = asset.payloadLocation else {
            return XCTFail("Legacy Copy must own the saved image payload")
        }
        try await repository.clearClipboardHistory()
        let survivingCapture = try await repository.asset(id: asset.id, in: .captureHistory)
        let survivingBytes = try await repository.readManagedBlob(id: blobID, fileExtension: ext)
        XCTAssertEqual(survivingCapture?.scopes, [.captureHistory])
        XCTAssertEqual(survivingBytes, output.pngData)
        await repository.close()
    }

    @MainActor
    func testScrollingQuickAccessCopySurvivesNextCaptureAndRestoresClipboardHistory() async throws {
        let repository = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let board = NSPasteboard(name: .init("com.weavepivot.test.scrolling-quick-copy.\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        let coordinator = CaptureCoordinator(
            repository: repository,
            permissionProvider: StubCapturePermissionProvider(state: .granted),
            capturer: StubRegionCapturer(),
            pasteboardWriter: { data, _ in
                board.prepareForNewContents(with: [.currentHostOnly])
                XCTAssertTrue(board.setData(data, forType: .png))
            },
            presentsOverlays: false
        )
        defer { coordinator.shutDown() }
        coordinator.autoIndexCapturesInBackground = false
        let image = makeSolidCGImage(width: 120, height: 420, r: 0.2, g: 0.4, b: 0.6)
        let rect = CGRect(x: 10, y: 20, width: image.width, height: image.height)
        var stitcher = CaptureScrollStitcher(direction: .vertical)
        XCTAssertEqual(stitcher.appendFrame(image), .seeded)
        coordinator.activeScrollingStitcher = stitcher
        coordinator.activeScrollingRegion = CaptureRegion(
            displayID: 1, globalPointsRect: rect, displayLocalSourceRect: rect,
            pixelWidth: image.width, pixelHeight: image.height, backingScaleFactor: 1
        )
        coordinator.finishScrollingSession()
        let pending = try XCTUnwrap(coordinator.collectionTask)
        let firstResult = await pending.value
        let first = try XCTUnwrap(firstResult)
        let output = try XCTUnwrap(coordinator.lastOutput)
        let cardID = try XCTUnwrap(coordinator.quickAccessStack.entries.first?.id)
        XCTAssertEqual(board.data(forType: .png), output.pngData)

        // Re-copying a completed card is an explicit action, even after the original clipboard
        // ownership was cleared and another capture starts before its async publication runs.
        try await repository.clearClipboardHistory()
        board.prepareForNewContents(with: [.currentHostOnly])
        XCTAssertTrue(board.setString("Synthetic intervening copy", forType: .string))
        let recopied = expectation(description: "Completed long capture is recorded after Copy")
        coordinator.onCaptureHistoryRecorded = { _, _ in recopied.fulfill() }
        coordinator.makeQuickAccessCallbacks().onCopy(cardID)
        coordinator.cancelTransientCaptureSession()
        let nextImage = makeSolidCGImage(width: 48, height: 32, r: 0.8, g: 0.2, b: 0.1)
        let nextRect = CGRect(x: 0, y: 0, width: nextImage.width, height: nextImage.height)
        let nextOutput = try SystemScreenCaptureBroker.finalizeOutput(
            cgImage: nextImage,
            region: CaptureRegion(
                displayID: 1, globalPointsRect: nextRect, displayLocalSourceRect: nextRect,
                pixelWidth: nextImage.width, pixelHeight: nextImage.height, backingScaleFactor: 1
            ),
            options: CaptureOutputOptions()
        )
        coordinator.lastOriginalOutput = nextOutput
        coordinator.lastOutput = nextOutput
        coordinator.lastAnnotationDocument = CaptureAnnotationDocument(items: [
            CaptureAnnotationItem(
                tool: .rectangle,
                startNormalized: CGPoint(x: 0.1, y: 0.1),
                endNormalized: CGPoint(x: 0.9, y: 0.9)
            )
        ])
        XCTAssertEqual(board.data(forType: .png), output.pngData)
        await fulfillment(of: [recopied], timeout: 2)

        let clipboard = try await repository.query(AssetQuery(scope: .clipboardHistory))
        let capture = try await repository.asset(id: first.id, in: .captureHistory)
        let desk = try await repository.query(AssetQuery(scope: .deskResident))
        XCTAssertEqual(clipboard.map(\.id), [first.id], "Copy must restore history without duplicating the capture")
        XCTAssertEqual(capture?.scopes, [.captureHistory, .clipboardHistory])
        XCTAssertTrue(desk.isEmpty)
        XCTAssertEqual(coordinator.quickAccessCardCount, 0)
        let project = try await repository.fetchCaptureProject(id: first.id)
        XCTAssertFalse(project?.hasNonDestructiveEdits ?? true, "The next capture's annotations must not enter the completed card")
        guard case .managedBlob(let blobID, let ext) = try XCTUnwrap(capture).payloadLocation else {
            return XCTFail("The completed long capture must retain its own image payload")
        }
        let storedBytes = try await repository.readManagedBlob(id: blobID, fileExtension: ext)
        XCTAssertEqual(storedBytes, output.pngData)
        await repository.close()
    }

    @MainActor
    func testCaptureCoordinatorDualTrackFlightAndRecordingSourceRegion() async throws {
        let blobStore = try ManagedBlobStore(mode: .memoryOnly)
        let repository = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobStore)
        let displayID: CGDirectDisplayID = 42
        let display = CaptureDisplayGeometry(
            displayID: displayID,
            framePoints: CGRect(x: 0, y: 0, width: 1440, height: 900),
            backingScaleFactor: 2
        )
        let frozenCG = makeSolidCGImage(width: 2880, height: 1800, r: 0.1, g: 0.6, b: 0.4)
        let rect = CGRect(x: 200, y: 260, width: 320, height: 180)
        let coordinator = CaptureCoordinator(
            repository: repository,
            permissionProvider: StubCapturePermissionProvider(state: .granted),
            capturer: StubRegionCapturer(),
            pasteboardResultWriter: { _, _ in true },
            textPasteboardWriter: { _ in },
            presentsOverlays: false
        )
        coordinator.autoIndexCapturesInBackground = false

        var flights: [CaptureFlightPayload] = []
        var collectedRegions: [CaptureRegion] = []
        coordinator.onCaptureFlightRequested = { payload in flights.append(payload) }
        coordinator.onAssetCollected = { _, region in collectedRegions.append(region) }

        let snapshot = CaptureFrozenSnapshot(
            displays: [display],
            framesByDisplayID: [displayID: frozenCG],
            windowHints: []
        )

        // 1. Inline Copy -> Tier-A `.quickArc`, real displayID + 16:9 aspect, no `.deskResident` collect.
        coordinator.installFrozenSnapshotForTesting(snapshot)
        coordinator.presentInlineAnnotationStage(globalRect: rect, windowID: nil, displays: [display])
        await coordinator.commitInlineCapture(action: .copy)
        XCTAssertEqual(flights.count, 1)
        XCTAssertEqual(flights.first?.intent, .quickArc)
        XCTAssertEqual(flights.first?.sourceScreenID, 42)
        XCTAssertEqual(flights.first?.aspectRatio ?? 0, 320.0 / 180.0, accuracy: 0.01)
        XCTAssertEqual(collectedRegions.count, 0)

        // 2. Inline Collect to Desk -> Tier-B `.deliberateCollect` + `.deskResident` collect.
        flights.removeAll()
        coordinator.installFrozenSnapshotForTesting(snapshot)
        coordinator.presentInlineAnnotationStage(globalRect: rect, windowID: nil, displays: [display])
        await coordinator.commitInlineCapture(action: .collectToDesk)
        XCTAssertEqual(flights.count, 1)
        XCTAssertEqual(flights.first?.intent, .deliberateCollect)
        XCTAssertEqual(collectedRegions.count, 1)

        // 3. No-flight rule: Pin & OCR emit zero Island flights.
        flights.removeAll()
        coordinator.installFrozenSnapshotForTesting(snapshot)
        coordinator.presentInlineAnnotationStage(globalRect: rect, windowID: nil, displays: [display])
        await coordinator.commitInlineCapture(action: .pin)
        coordinator.installFrozenSnapshotForTesting(snapshot)
        coordinator.presentInlineAnnotationStage(globalRect: rect, windowID: nil, displays: [display])
        await coordinator.commitInlineCapture(action: .ocr)
        XCTAssertTrue(flights.isEmpty, "Pin and OCR must never trigger Island arrival flights")

        // 4. Recording finish preserves real `sourceRegion` (displayID != 0) instead of synthetic 0.
        collectedRegions.removeAll()
        let recordingRegion = CaptureRegion(
            displayID: 42,
            globalPointsRect: rect,
            displayLocalSourceRect: rect,
            pixelWidth: 640,
            pixelHeight: 360,
            backingScaleFactor: 2
        )
        let dummyResult = CaptureRecordingResult(
            format: .gif,
            data: Data([0x47, 0x49, 0x46, 0x38, 0x39, 0x61]),
            pixelWidth: 640,
            pixelHeight: 360,
            durationSeconds: 1.5,
            frameCount: 24
        )
        let deskScopes: Set<RetentionScope> = [.captureHistory, .deskResident]
        let stored = await coordinator.publishRecordingOrAnimationBlob(
            data: dummyResult.data,
            fileExtension: "gif",
            kind: .image,
            titlePrefix: "Recording",
            pixelWidth: 640,
            pixelHeight: 360,
            fingerprintPrefix: "capture-rec-gif",
            scopes: deskScopes,
            sourceRegion: recordingRegion,
            recordingResult: dummyResult
        )
        XCTAssertNotNil(stored)
        XCTAssertEqual(collectedRegions.last?.displayID, 42)
        XCTAssertEqual(collectedRegions.last?.globalPointsRect, rect)

        coordinator.shutDown()
        await repository.close()
    }
}
