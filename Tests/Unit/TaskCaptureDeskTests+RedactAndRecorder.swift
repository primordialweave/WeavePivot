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
    // MARK: - Phase 2 Tests (`CAP-P2-01` ~ `CAP-P2-06`)

    func testSmartRedactEngineDetectsSecretsPIIAndAppliesIrreversibleCrafts() throws {
        // Test synthetic fake patterns (non-real credentials)
        let sample = "Contact alice@example.com or 192.168.1.42 token=sk-1234567890abcdefghijklmno custom=PROJ-9988"
        let spans = CaptureSmartRedactEngine.detectSensitiveSpans(
            in: sample,
            customPatterns: [#"PROJ-\d{4}"#]
        )
        XCTAssertTrue(spans.contains { $0.category == .email })
        XCTAssertTrue(spans.contains { $0.category == .ipAddress })
        XCTAssertTrue(spans.contains { $0.category == .secretToken })
        // Masked previews must NEVER expose the raw secret verbatim
        XCTAssertFalse(spans.contains { $0.maskedPreview.contains("1234567890") })
        XCTAssertFalse(spans.contains { $0.maskedPreview.contains("PROJ-9988") })

        // Render solid obsidian bar & seamless erase onto a 100x100 bright image with a dark stripe in the center
        let cs = CGColorSpaceCreateDeviceRGB()
        let ctx = try XCTUnwrap(CGContext(
            data: nil, width: 100, height: 100, bitsPerComponent: 8, bytesPerRow: 400,
            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        ctx.setFillColor(CGColor(red: 0.94, green: 0.96, blue: 0.95, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: 100, height: 100))
        ctx.setFillColor(CGColor(red: 0.05, green: 0.05, blue: 0.05, alpha: 1.0))
        ctx.fill(CGRect(x: 20, y: 40, width: 60, height: 20))
        let base = try XCTUnwrap(ctx.makeImage())

        let candidate = CaptureRedactionCandidate(
            category: .secretToken,
            label: "Secret · sk••••no",
            normalizedRect: CGRect(x: 0.2, y: 0.4, width: 0.6, height: 0.2),
            isEnabled: true
        )
        var docErase = CaptureAnnotationDocument()
        XCTAssertEqual(CaptureSmartRedactEngine.applyCandidates([candidate], style: .seamlessErase, to: &docErase), 1)
        let erased = try XCTUnwrap(docErase.render(onto: base))
        let centerAfterErase = try XCTUnwrap(CapturePrecisionInstrumentEngine.sampleRGBA(in: erased, normalizedPoint: CGPoint(x: 0.5, y: 0.5)))
        // Seamless erase must lift the dark stripe back to bright perimeter background (> 200 RGB)!
        XCTAssertGreaterThan(centerAfterErase.red, 200)

        var docSolid = CaptureAnnotationDocument()
        XCTAssertEqual(CaptureSmartRedactEngine.applyCandidates([candidate], style: .solidObsidian, to: &docSolid), 1)
        let redacted = try XCTUnwrap(docSolid.render(onto: base))
        let centerAfterSolid = try XCTUnwrap(CapturePrecisionInstrumentEngine.sampleRGBA(in: redacted, normalizedPoint: CGPoint(x: 0.5, y: 0.5)))
        XCTAssertLessThan(centerAfterSolid.red, 35)
    }

    func testSongPorcelainGalleryFrameStudioAutoBalancePresetsAndUndo() throws {
        // Create an image with uneven left/right uniform borders (left=24px, right=4px)
        let cs = CGColorSpaceCreateDeviceRGB()
        let ctx = try XCTUnwrap(CGContext(
            data: nil, width: 160, height: 100, bitsPerComponent: 8, bytesPerRow: 160 * 4,
            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        ctx.setFillColor(CGColor(red: 0.95, green: 0.95, blue: 0.95, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: 160, height: 100))
        ctx.setFillColor(CGColor(red: 0.12, green: 0.48, blue: 0.36, alpha: 1.0))
        ctx.fill(CGRect(x: 24, y: 10, width: 132, height: 80))
        let base = try XCTUnwrap(ctx.makeImage())

        let balanced = CaptureGalleryFrameRenderer.autoBalancedImage(from: base)
        XCTAssertLessThan(balanced.width, base.width)

        var doc = CaptureAnnotationDocument()
        for backdrop in CaptureFrameBackdrop.allCases {
            let cfg = CaptureGalleryFrameConfig(
                isEnabled: true,
                backdrop: backdrop,
                aspectPreset: .wide16x9,
                windowChrome: .minimalMacOS,
                autoBalancePadding: true,
                showsVermilionSeal: true
            )
            doc.setGalleryFrame(cfg)
            let framed = try XCTUnwrap(doc.render(onto: base))
            let ratio = CGFloat(framed.width) / CGFloat(framed.height)
            XCTAssertEqual(ratio, 16.0 / 9.0, accuracy: 0.03)
        }

        // JSON persistence & undo restore clean unframed state
        let json = try XCTUnwrap(doc.encodedJSON())
        let decoded = try XCTUnwrap(CaptureAnnotationDocument.decodeJSON(json))
        XCTAssertEqual(decoded.galleryFrame?.isEnabled, true)
        XCTAssertEqual(decoded.galleryFrame?.showsVermilionSeal, true)

        doc.setGalleryFrame(nil)
        XCTAssertNil(doc.galleryFrame)
        XCTAssertTrue(doc.undo())
        XCTAssertEqual(doc.galleryFrame?.isEnabled, true)
    }

    func testScrollingStitcherVerticalHorizontalStickyHeaderAndMemoryCap() throws {
        // Synthesize a 120x320 rich striped scrolling page with unique band colors every 20px
        let cs = CGColorSpaceCreateDeviceRGB()
        let fullW = 120, fullH = 320
        let fullCtx = try XCTUnwrap(CGContext(
            data: nil, width: fullW, height: fullH, bitsPerComponent: 8, bytesPerRow: fullW * 4,
            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        for band in 0..<16 {
            let r = CGFloat((band * 53 + 20) % 230) / 255.0
            let g = CGFloat((band * 97 + 40) % 230) / 255.0
            let b = CGFloat((band * 131 + 60) % 230) / 255.0
            fullCtx.setFillColor(CGColor(red: r, green: g, blue: b, alpha: 1.0))
            fullCtx.fill(CGRect(x: 0, y: band * 20, width: fullW, height: 20))
        }
        let fullPage = try XCTUnwrap(fullCtx.makeImage())

        let viewportH = 140
        let frame0 = try XCTUnwrap(fullPage.cropping(to: CGRect(x: 0, y: 0, width: fullW, height: viewportH)))
        let frame1 = try XCTUnwrap(fullPage.cropping(to: CGRect(x: 0, y: 50, width: fullW, height: viewportH)))
        let frame2 = try XCTUnwrap(fullPage.cropping(to: CGRect(x: 0, y: 100, width: fullW, height: viewportH)))

        var stitcher = CaptureScrollStitcher(direction: .vertical, maxOutputDimension: 600, maxOutputPixels: 2_000_000)
        XCTAssertEqual(stitcher.appendFrame(frame0), .seeded)
        XCTAssertEqual(stitcher.appendFrame(frame0), .unchanged)
        if case .stitched(let delta1) = stitcher.appendFrame(frame1) {
            XCTAssertTrue(abs(delta1 - 50) <= 2, "Expected ~50px vertical shift, got \(delta1)")
        } else {
            XCTFail("Expected vertical stitch for frame1")
        }
        if case .stitched(let delta2) = stitcher.appendFrame(frame2) {
            XCTAssertTrue(abs(delta2 - 50) <= 2, "Expected ~50px vertical shift, got \(delta2)")
        } else {
            XCTFail("Expected vertical stitch for frame2")
        }
        XCTAssertTrue(abs(Int(stitcher.currentPixelSize.height) - 240) <= 4)

        // Head/tail trim reduces final height non-destructively
        stitcher.headTrimFraction = 0.1
        stitcher.tailTrimFraction = 0.1
        let trimmed = try XCTUnwrap(stitcher.finalTrimmedImage())
        XCTAssertLessThan(trimmed.height, Int(stitcher.currentPixelSize.height))

        // Horizontal scroll stitching test
        let hW = 300, hH = 100
        let hCtx = try XCTUnwrap(CGContext(
            data: nil, width: hW, height: hH, bitsPerComponent: 8, bytesPerRow: hW * 4,
            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        for band in 0..<15 {
            hCtx.setFillColor(CGColor(
                red: CGFloat((band * 47 + 30) % 230) / 255.0,
                green: CGFloat((band * 89 + 50) % 230) / 255.0,
                blue: CGFloat((band * 127 + 70) % 230) / 255.0,
                alpha: 1.0
            ))
            hCtx.fill(CGRect(x: band * 20, y: 0, width: 20, height: hH))
        }
        let widePage = try XCTUnwrap(hCtx.makeImage())
        let hFrame0 = try XCTUnwrap(widePage.cropping(to: CGRect(x: 0, y: 0, width: 140, height: hH)))
        let hFrame1 = try XCTUnwrap(widePage.cropping(to: CGRect(x: 50, y: 0, width: 140, height: hH)))
        var hStitcher = CaptureScrollStitcher(direction: .horizontal)
        XCTAssertEqual(hStitcher.appendFrame(hFrame0), .seeded)
        if case .stitched(let dx) = hStitcher.appendFrame(hFrame1) {
            XCTAssertTrue(abs(dx - 50) <= 2, "Expected ~50px horizontal shift, got \(dx)")
        } else {
            XCTFail("Expected horizontal stitch for hFrame1")
        }
    }

    @MainActor
    func testJadePinning2ZoomEdgeFoldAndReopenLastClosed() {
        // 1. Zoom scale clamping & center preservation
        let zoomed = JadePinZoomModel.adjustedScale(current: 1.0, deltaY: 20)
        XCTAssertGreaterThan(zoomed, 1.0)
        XCTAssertEqual(JadePinZoomModel.adjustedScale(current: 3.0, deltaY: 50), JadePinZoomModel.maxScale)
        let scaled = JadePinZoomModel.scaledFrame(
            currentFrame: CGRect(x: 100, y: 100, width: 300, height: 200),
            baseSize: CGSize(width: 300, height: 200),
            nextScale: 1.5
        )
        XCTAssertEqual(scaled.width, 450)
        XCTAssertEqual(scaled.height, 300)

        // 2. Screen-edge micro-tab detection & folding/unfolding
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        XCTAssertEqual(JadePinEdgeDock.detectedFlushEdge(frame: CGRect(x: 1, y: 200, width: 280, height: 180), in: screen), .leading)
        XCTAssertEqual(JadePinEdgeDock.detectedFlushEdge(frame: CGRect(x: 1160, y: 200, width: 280, height: 180), in: screen), .trailing)
        let folded = JadePinEdgeDock.foldedFrame(for: CGRect(x: 1160, y: 200, width: 280, height: 180), edge: .trailing, on: screen)
        XCTAssertEqual(folded.width, JadePinEdgeDock.microTabWidth)
        XCTAssertEqual(folded.maxX, screen.maxX)

        // 3. JadePinOverlayManager reopen last closed pin
        let manager = JadePinOverlayManager()
        let id = UUID()
        manager.pin(assetID: id, payload: .image(NSImage(size: NSSize(width: 240, height: 160))), presentWindow: false)
        XCTAssertEqual(manager.count, 1)
        manager.unpin(assetID: id)
        XCTAssertEqual(manager.count, 0)
        XCTAssertTrue(manager.canReopenLastClosed)
        XCTAssertTrue(manager.reopenLastClosed(presentWindow: false))
        XCTAssertEqual(manager.count, 1)
        manager.dismissAll()
    }

    func testVisionIntelligenceTableTSVExtractionAndBarcodeClassification() throws {
        let blocks = [
            CaptureRecognizedTextBlock(rawText: "Item", normalizedRect: CGRect(x: 0.1, y: 0.1, width: 0.2, height: 0.04)),
            CaptureRecognizedTextBlock(rawText: "Price", normalizedRect: CGRect(x: 0.5, y: 0.1, width: 0.2, height: 0.04)),
            CaptureRecognizedTextBlock(rawText: "Celadon", normalizedRect: CGRect(x: 0.1, y: 0.2, width: 0.2, height: 0.04)),
            CaptureRecognizedTextBlock(rawText: "120", normalizedRect: CGRect(x: 0.5, y: 0.2, width: 0.2, height: 0.04))
        ]
        let tsv = try XCTUnwrap(CaptureVisionIntelligenceEngine.extractTableTSV(from: blocks))
        XCTAssertEqual(tsv, "Item\tPrice\nCeladon\t120")

        XCTAssertEqual(CaptureDetectedBarcode.classify(payload: "https://primordialweave.dev"), .webURL(URL(string: "https://primordialweave.dev")!))
        XCTAssertEqual(CaptureDetectedBarcode.classify(payload: "WIFI:T:WPA;S:WeaveStudio;P:secret;;"), .wifi(ssid: "WeaveStudio"))
        XCTAssertEqual(CaptureDetectedBarcode.classify(payload: "plain-code-123"), .plainText)
    }

    func testPrecisionInstrumentsOKLCHWCAGAPCAAndFourWayPixelRuler() throws {
        // 1. OKLCH conversion accuracy on canonical white, black & celadon jade
        let white = WeaveRGBA(hex: 0xFFFFFF)
        let black = WeaveRGBA(hex: 0x000000)
        let jade = WeaveRGBA(hex: 0x67D0B1)
        XCTAssertEqual(AssetContextDetector.formattedColor(white, as: .oklch), "oklch(100.0% 0.000 0.0)")
        XCTAssertEqual(AssetContextDetector.formattedColor(black, as: .oklch), "oklch(0.0% 0.000 0.0)")
        let jadeOKLCH = WeaveOKLCH.from(rgba: jade)
        XCTAssertGreaterThan(jadeOKLCH.lightness, 0.72)
        XCTAssertGreaterThan(jadeOKLCH.chroma, 0.08)

        // 2. WCAG 2.2 + APCA W3 contrast analysis
        let bw = CaptureContrastAnalyzer.analyze(foreground: black, background: white)
        XCTAssertEqual(bw.wcagRatio, 21.0, accuracy: 0.05)
        XCTAssertEqual(bw.wcagGrade, .aaa)
        XCTAssertGreaterThan(bw.apcaLc, 100.0)
        XCTAssertTrue(bw.passesAPCABodyText)

        let ww = CaptureContrastAnalyzer.analyze(foreground: white, background: white)
        XCTAssertEqual(ww.wcagRatio, 1.0, accuracy: 0.01)
        XCTAssertEqual(ww.wcagGrade, .fail)

        // 3. 4-Way Automatic Pixel Ruler on a sharp 80x50 card inside a 200x150 canvas
        let cs = CGColorSpaceCreateDeviceRGB()
        let ctx = try XCTUnwrap(CGContext(
            data: nil, width: 200, height: 150, bitsPerComponent: 8, bytesPerRow: 200 * 4,
            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        ctx.setFillColor(CGColor(red: 0.08, green: 0.12, blue: 0.10, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: 200, height: 150))
        ctx.setFillColor(CGColor(red: 0.96, green: 0.98, blue: 0.97, alpha: 1.0))
        // Card occupies x=[60..<140] (80px), top-left y=[50..<100] (50px)
        ctx.fill(CGRect(x: 60, y: 50, width: 80, height: 50))
        let img = try XCTUnwrap(ctx.makeImage())

        let ruler = try XCTUnwrap(
            CapturePrecisionInstrumentEngine.measureFourWayRuler(
                in: img,
                normalizedSeed: CGPoint(x: 0.5, y: 0.5)
            )
        )
        XCTAssertEqual(ruler.widthPixels, 80)
        XCTAssertEqual(ruler.heightPixels, 50)
        XCTAssertEqual(ruler.label, "80 × 50 px")
    }

    // MARK: - Phase 3 Tests (`CAP-P3-01` ~ `CAP-P3-04`)

    @MainActor
    func testMultiImageNonDestructiveCompositionDiffCurtainAndAnimatedGIFExport() throws {
        // Build distinct 160x100 "Before" (dark obsidian) and "After" (celadon jade) test images
        func solidImage(width: Int, height: Int, r: CGFloat, g: CGFloat, b: CGFloat) throws -> CGImage {
            let cs = CGColorSpaceCreateDeviceRGB()
            let ctx = try XCTUnwrap(CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            ctx.setFillColor(CGColor(red: r, green: g, blue: b, alpha: 1.0))
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
            return try XCTUnwrap(ctx.makeImage())
        }

        let before = try solidImage(width: 160, height: 100, r: 0.08, g: 0.10, b: 0.12)
        let after = try solidImage(width: 160, height: 100, r: 0.40, g: 0.82, b: 0.69)

        // 1. Non-destructive multi-image canvas composition: append, hit-test, drag, resize, undo/redo, JSON round-trip & render
        let layer = try XCTUnwrap(
            CaptureCompositeImageLayer.make(
                from: after,
                rectNormalized: CGRect(x: 0.20, y: 0.20, width: 0.40, height: 0.40)
            )
        )
        var doc = CaptureAnnotationDocument()
        doc.appendCompositeImage(layer)
        XCTAssertEqual(doc.compositeImages.count, 1)
        XCTAssertFalse(doc.isEmpty)
        XCTAssertEqual(doc.hitTestCompositeImage(at: CGPoint(x: 0.35, y: 0.35)), layer.id)
        XCTAssertNil(doc.hitTestCompositeImage(at: CGPoint(x: 0.02, y: 0.02)))

        let moved = layer.translated(by: CGPoint(x: 0.15, y: 0.10))
        XCTAssertEqual(moved.rectNormalized.minX, 0.35, accuracy: 0.001)
        let resized = moved.resized(handle: .bottomRight, to: CGPoint(x: 0.90, y: 0.85))
        XCTAssertEqual(resized.rectNormalized.maxX, 0.90, accuracy: 0.001)

        let snap = doc.compositeImages
        XCTAssertTrue(doc.setCompositeImageLive(resized))
        doc.commitCompositeImageUndoCheckpoint(from: snap)
        XCTAssertTrue(doc.canUndo)

        // JSON persistence round-trip preserves composite layers
        let encoded = try XCTUnwrap(doc.encodedJSON())
        let decoded = try XCTUnwrap(CaptureAnnotationDocument.decodeJSON(encoded))
        XCTAssertEqual(decoded.compositeImages.count, 1)
        XCTAssertEqual(decoded.compositeImages.first?.rectNormalized.maxX ?? 0, 0.90, accuracy: 0.001)

        let composited = try XCTUnwrap(decoded.render(onto: before))
        // Center of composite overlay should now sample bright celadon green channel
        let sampledOverlay = try XCTUnwrap(CapturePrecisionInstrumentEngine.sampleRGBA(in: composited, normalizedPoint: CGPoint(x: 0.60, y: 0.55)))
        XCTAssertGreaterThan(Int(sampledOverlay.green), 170)

        XCTAssertTrue(doc.undo())
        XCTAssertEqual(doc.compositeImages.first?.rectNormalized.minX ?? 0, 0.20, accuracy: 0.001)
        XCTAssertTrue(doc.undo())
        XCTAssertTrue(doc.compositeImages.isEmpty)
        XCTAssertTrue(doc.redo())
        XCTAssertEqual(doc.compositeImages.count, 1)

        // 2. Diff Curtain split frame & animated GIF exports
        let splitFrame = try XCTUnwrap(
            CaptureDiffCurtainEngine.renderComparisonFrame(
                before: before,
                after: after,
                mode: .curtainSplit,
                splitFraction: 0.5,
                showDivider: true
            )
        )
        let leftPixel = try XCTUnwrap(CapturePrecisionInstrumentEngine.sampleRGBA(in: splitFrame, normalizedPoint: CGPoint(x: 0.2, y: 0.5)))
        let rightPixel = try XCTUnwrap(CapturePrecisionInstrumentEngine.sampleRGBA(in: splitFrame, normalizedPoint: CGPoint(x: 0.8, y: 0.5)))
        XCTAssertLessThan(Int(leftPixel.green), 50)
        XCTAssertGreaterThan(Int(rightPixel.green), 170)

        let flipGIF = try XCTUnwrap(CaptureDiffCurtainEngine.exportDiffGIF(before: before, after: after, style: .twoFrameFlip))
        let flipSrc = try XCTUnwrap(CGImageSourceCreateWithData(flipGIF as CFData, nil))
        XCTAssertEqual(CGImageSourceGetCount(flipSrc), 2)

        let wipeGIF = try XCTUnwrap(CaptureDiffCurtainEngine.exportDiffGIF(before: before, after: after, style: .curtainWipe))
        let wipeSrc = try XCTUnwrap(CGImageSourceCreateWithData(wipeGIF as CFData, nil))
        XCTAssertGreaterThanOrEqual(CGImageSourceGetCount(wipeSrc), 8)

        // 3. Headless Diff Curtain Jade Pin lifecycle
        let manager = JadePinOverlayManager()
        let beforeNS = NSImage(cgImage: before, size: NSSize(width: 160, height: 100))
        let afterNS = NSImage(cgImage: after, size: NSSize(width: 160, height: 100))
        manager.pinDiffComparison(before: beforeNS, after: afterNS, presentWindow: false)
        XCTAssertEqual(manager.count, 1)
        manager.dismissAll()
        XCTAssertEqual(manager.count, 0)
    }

    func testCaptureHistorySmartSearchOCRQRSourceAppPinyinAndMistZeroLeak() async throws {
        let vision = CaptureVisionAnalysisResult(
            textBlocks: [],
            cleanedFullText: "季度架构评审 Quarterly Review",
            tableTSV: nil,
            barcodes: [
                CaptureDetectedBarcode(
                    payload: "https://primordialweave.dev/release",
                    symbology: "VNBarcodeSymbologyQR",
                    normalizedRect: CGRect(x: 0.1, y: 0.1, width: 0.2, height: 0.2)
                )
            ]
        )
        let indexPayload = CaptureSearchIndexBuilder.buildPayload(
            from: vision,
            sourceBundleID: "com.figma.Desktop",
            sourceAppName: "Figma"
        )
        XCTAssertTrue(indexPayload.contains("季度架构评审"))
        XCTAssertTrue(indexPayload.contains("[QR] https://primordialweave.dev/release"))
        XCTAssertTrue(indexPayload.contains("Figma"))

        let now = Date()
        let captureA = WeaveAsset(
            id: UUID(),
            kind: .image,
            scopes: [.deskResident],
            payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "png"),
            plainText: indexPayload,
            contentFingerprint: "capture-png:aaa",
            sourceBundleID: "com.figma.Desktop",
            isPinned: false,
            sourceAvailability: .available,
            byteCount: 2048,
            createdAt: now,
            updatedAt: now,
            tags: ["design-spec"]
        )
        let captureB = WeaveAsset(
            id: UUID(),
            kind: .image,
            scopes: [.deskResident],
            payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "png"),
            plainText: "Swift 6 Concurrency Diagnostics",
            contentFingerprint: "capture-png:bbb",
            sourceBundleID: "com.apple.dt.Xcode",
            isPinned: false,
            sourceAvailability: .available,
            byteCount: 1024,
            createdAt: now,
            updatedAt: now,
            tags: ["build-log"]
        )

        let resolver: (String) -> String? = { id in
            id == "com.figma.Desktop" ? "Figma" : "Xcode"
        }
        // Match by OCR text, QR payload, source App, tag, and Chinese Pinyin initials
        XCTAssertEqual(CaptureHistorySearchFilter.filter([captureA, captureB], query: "Quarterly", mistEnabled: false, sourceAppNameProvider: resolver).map(\.id), [captureA.id])
        XCTAssertEqual(CaptureHistorySearchFilter.filter([captureA, captureB], query: "primordialweave.dev", mistEnabled: false, sourceAppNameProvider: resolver).map(\.id), [captureA.id])
        XCTAssertEqual(CaptureHistorySearchFilter.filter([captureA, captureB], query: "Xcode", mistEnabled: false, sourceAppNameProvider: resolver).map(\.id), [captureB.id])
        XCTAssertEqual(CaptureHistorySearchFilter.filter([captureA, captureB], query: "design-spec", mistEnabled: false, sourceAppNameProvider: resolver).map(\.id), [captureA.id])
        XCTAssertEqual(CaptureHistorySearchFilter.filter([captureA, captureB], query: "jdjgps", mistEnabled: false, sourceAppNameProvider: resolver).map(\.id), [captureA.id])

        // Mist Mode (`雾隐护盾`) zero side-channel leakage: OCR/QR/App queries must return empty
        XCTAssertTrue(CaptureHistorySearchFilter.filter([captureA, captureB], query: "Quarterly", mistEnabled: true, sourceAppNameProvider: resolver).isEmpty)
        XCTAssertTrue(CaptureHistorySearchFilter.filter([captureA, captureB], query: "Figma", mistEnabled: true, sourceAppNameProvider: resolver).isEmpty)
        XCTAssertEqual(CaptureHistorySearchFilter.filter([captureA, captureB], query: "image", mistEnabled: true, sourceAppNameProvider: resolver).count, 2)

        // Persist OCR+QR payload into SQLite FTS5 and verify retrieval
        let blobStore = try ManagedBlobStore(mode: .memoryOnly)
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobStore)
        let published = try await repo.publishManagedAssets([
            .init(asset: captureA, title: "160 × 100 PNG", searchText: "screenshot", blobData: Data([0x89, 0x50, 0x4E, 0x47]))
        ])
        let storedID = try XCTUnwrap(published.first?.id)
        let indexed = try await repo.updateImageOCRText(id: storedID, ocrText: indexPayload)
        XCTAssertEqual(indexed?.ocrText, indexPayload)
        let ftsHits = try await repo.query(AssetQuery(scope: .deskResident, searchText: "primordialweave"))
        XCTAssertEqual(ftsHits.map(\.id), [storedID])
        await repo.close()
    }

    @MainActor
    func testCaptureFlowOperatorsSmartRedactGalleryFrameStitchAndMultiPagePDF() async throws {
        func makeBlockImage(width: Int, height: Int, hex: UInt32) throws -> CGImage {
            let cs = CGColorSpaceCreateDeviceRGB()
            let ctx = try XCTUnwrap(CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            let r = CGFloat((hex >> 16) & 0xFF) / 255.0
            let g = CGFloat((hex >> 8) & 0xFF) / 255.0
            let b = CGFloat(hex & 0xFF) / 255.0
            ctx.setFillColor(CGColor(red: r, green: g, blue: b, alpha: 1.0))
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
            return try XCTUnwrap(ctx.makeImage())
        }

        let img1 = try makeBlockImage(width: 120, height: 80, hex: 0x67D0B1)
        let img2 = try makeBlockImage(width: 100, height: 60, hex: 0xD94F3D)

        // 1. Direct horizontal & vertical stitching math
        let vertical = try XCTUnwrap(CaptureFlowImageService.stitchImages([img1, img2], axis: .vertical, spacing: 10))
        XCTAssertEqual(vertical.width, 120)
        XCTAssertEqual(vertical.height, 80 + 60 + 10)

        let horizontal = try XCTUnwrap(CaptureFlowImageService.stitchImages([img1, img2], axis: .horizontal, spacing: 12))
        XCTAssertEqual(horizontal.width, 120 + 100 + 12)
        XCTAssertEqual(horizontal.height, 80)

        // 2. Direct multi-page PDF generation verified by CoreGraphics CGPDFDocument
        let pdfData = try XCTUnwrap(CaptureFlowImageService.exportMultiPagePDF(images: [img1, img2], title: "SpecPack"))
        let provider = try XCTUnwrap(CGDataProvider(data: pdfData as CFData))
        let pdfDoc = try XCTUnwrap(CGPDFDocument(provider))
        XCTAssertEqual(pdfDoc.numberOfPages, 2)

        // 3. End-to-end WorkflowOrchestrator execution chaining Smart Redact -> Gallery Frame -> Multi-Page PDF
        let blobStore = try ManagedBlobStore(mode: .memoryOnly)
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobStore)
        let png1 = try XCTUnwrap(CaptureFlowImageService.encodePNG(img1))
        let png2 = try XCTUnwrap(CaptureFlowImageService.encodePNG(img2))
        let now = Date()
        let a1 = WeaveAsset(
            id: UUID(), kind: .image, scopes: [.deskResident],
            payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "png"),
            contentFingerprint: "capture-png:flow1", sourceBundleID: nil,
            isPinned: false, sourceAvailability: .available, byteCount: Int64(png1.count),
            createdAt: now, updatedAt: now
        )
        let a2 = WeaveAsset(
            id: UUID(), kind: .image, scopes: [.deskResident],
            payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "png"),
            contentFingerprint: "capture-png:flow2", sourceBundleID: nil,
            isPinned: false, sourceAvailability: .available, byteCount: Int64(png2.count),
            createdAt: now, updatedAt: now
        )
        _ = try await repo.publishManagedAssets([
            .init(asset: a1, title: "Shot 1", searchText: "shot1", blobData: png1),
            .init(asset: a2, title: "Shot 2", searchText: "shot2", blobData: png2)
        ])

        let coordinator = CaptureCoordinator(repository: repo, pasteboardWriter: { _, _ in }, presentsOverlays: false)
        coordinator.autoIndexCapturesInBackground = false
        let capturePlugin = CapturePlugin(coordinator: coordinator)
        XCTAssertEqual(capturePlugin.flowSteps.count, 4)

        let orchestrator = WorkflowOrchestrator(
            repository: repo,
            store: WorkflowPersistenceStore(mode: .ephemeral),
            taskEngine: TaskEngine()
        )
        // This integration verifies redaction -> framing -> PDF, independent of Vision devices.
        orchestrator.captureOperatorProvider = CaptureFlowOperatorBridge(coordinator: coordinator) { _, _ in
            [CaptureRedactionCandidate(
                category: .email, label: "Synthetic email",
                normalizedRect: CGRect(x: 0.1, y: 0.2, width: 0.5, height: 0.2)
            )]
        }

        let pdfWorkflow = SerialWorkflowDefinition(
            name: "Capture Redact Frame PDF",
            steps: [
                WorkflowStep(kind: .captureSmartRedact(styleRaw: "secureMosaic", includeFaces: false)),
                WorkflowStep(kind: .captureGalleryFrame(backdropRaw: "songCeladon", aspectRaw: "auto", chromeRaw: "minimalMacOS", autoBalance: true, sealEnabled: true)),
                WorkflowStep(kind: .captureExportPDF(documentBaseName: "WeaveReport")),
                WorkflowStep(kind: .deliverOutput(copyTextToPasteboard: false, saveToDesk: true, exportDirectoryPath: nil))
            ]
        )
        XCTAssertTrue(WorkflowValidator.validate(pdfWorkflow).isEmpty)
        orchestrator.saveWorkflow(pdfWorkflow)
        orchestrator.stageAssets([a1.id, a2.id])

        let produced = await orchestrator.runWorkflow(id: pdfWorkflow.id)
        XCTAssertEqual(orchestrator.runHistory.first?.state, .succeeded)
        let producedAsset = try XCTUnwrap(produced.first)
        XCTAssertEqual(producedAsset.kind, .file)
        if case .managedBlob(let blobID, let ext) = producedAsset.payloadLocation {
            XCTAssertEqual(ext, "pdf")
            let storedPDF = try await repo.readManagedBlob(id: blobID, fileExtension: ext)
            let storedProvider = try XCTUnwrap(CGDataProvider(data: storedPDF as CFData))
            let storedPDFDoc = try XCTUnwrap(CGPDFDocument(storedProvider))
            XCTAssertEqual(storedPDFDoc.numberOfPages, 2)
        } else {
            XCTFail("Expected managed PDF blob output")
        }

        coordinator.shutDown()
        await repo.close()
    }

    func testQuickRecorderStaticGIFRefreshesAndClearsInputOverlays() async throws {
        let started = ProcessInfo.processInfo.systemUptime
        let counter = OSAllocatedUnfairLock(initialState: 0)
        let pipeline = CaptureQuickRecorderPipeline(
            options: CaptureRecordingOptions(format: .gif, fps: 10), width: 320, height: 240, startUptime: started
        ) { count in counter.withLock { $0 = count } }
        defer { pipeline.abortSync() }
        pipeline.enqueueSampleBuffer(try makeStaticRecordingSample(at: 1_000), type: .screen, effectiveTime: 0)
        try await Task.sleep(for: .milliseconds(100))
        pipeline.setLatestKeystroke(CaptureRecordingKeystrokeBadge(label: "⌘K", timestamp: ProcessInfo.processInfo.systemUptime - started))
        try await Task.sleep(for: .milliseconds(1_650))
        let afterExpiry = counter.withLock { $0 }
        XCTAssertGreaterThan(afterExpiry, 8, "A stationary desktop still needs frames while the badge is visible")
        XCTAssertLessThan(afterExpiry, 20, "Supplemental frames must respect the GIF rate")
        try await Task.sleep(for: .milliseconds(250))
        XCTAssertEqual(counter.withLock { $0 }, afterExpiry, "The refresh chain must stop after the clean frame")
        let elapsed = ProcessInfo.processInfo.systemUptime - started
        pipeline.endCapture(at: elapsed)
        let finished = await pipeline.finish(totalElapsed: elapsed)
        let result = try XCTUnwrap(finished)
        let source = try XCTUnwrap(CGImageSourceCreateWithData(result.data as CFData, nil))
        let count = CGImageSourceGetCount(source)
        let base = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let last = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, count - 1, nil))
        var maxChanged = 0
        var duration = 0.0
        for index in 0..<count {
            let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, index, nil))
            maxChanged = max(maxChanged, try recordingChangedPixelCount(image, comparedTo: base))
            let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
            let gif = properties?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
            duration += (gif?[kCGImagePropertyGIFUnclampedDelayTime] as? Double) ?? 0
        }
        XCTAssertGreaterThan(maxChanged, 100, "The exported GIF must contain the actual shortcut bubble")
        XCTAssertLessThan(try recordingChangedPixelCount(last, comparedTo: base), 10, "The final frame must be clean")
        XCTAssertEqual(duration, elapsed, accuracy: 0.12, "A long static tail must retain its elapsed duration")
    }

    func testQuickRecorderStaticMP4PauseResumeClearsDynamicOverlaysAndPreservesDuration() async throws {
        let started = ProcessInfo.processInfo.systemUptime
        let sourceStarted = 1_000.0
        let pipeline = CaptureQuickRecorderPipeline(
            options: CaptureRecordingOptions(format: .mp4, fps: 20, capturesSystemAudio: true, showsClickRipples: false, showsKeystrokes: false),
            width: 320, height: 240, startUptime: started,
            nowUptime: started, hostClockTime: CMTime(seconds: sourceStarted, preferredTimescale: 60_000)
        ) { _ in }
        defer { pipeline.abortSync() }
        try pipeline.prepareMP4WriterIfNeeded()
        pipeline.enqueueSampleBuffer(try makeStaticRecordingSample(at: sourceStarted), type: .screen, effectiveTime: 0)
        try await Task.sleep(for: .milliseconds(120))
        let pauseStarted = ProcessInfo.processInfo.systemUptime
        pipeline.setPaused(true)
        try await Task.sleep(for: .milliseconds(450))
        let resumeTime = ProcessInfo.processInfo.systemUptime
        pipeline.setPaused(false)
        pipeline.enqueueSampleBuffer(
            try makeRecordingAudioSample(at: sourceStarted + resumeTime - started + 0.01),
            type: .audio, effectiveTime: resumeTime - started + 0.01
        )
        // Simulates enabling the existing input monitor after recording has begun.
        pipeline.setLatestKeystroke(CaptureRecordingKeystrokeBadge(label: "⌘L", timestamp: resumeTime - started))
        try await Task.sleep(for: .milliseconds(300))
        pipeline.setLatestKeystroke(nil)
        let pausedDuration = resumeTime - pauseStarted
        let rippleElapsed = ProcessInfo.processInfo.systemUptime - started
        pipeline.appendRipple(CaptureRecordingClickRipple(normalizedPoint: CGPoint(x: 0.5, y: 0.5), timestamp: rippleElapsed))
        try await Task.sleep(for: .milliseconds(120))
        let clearRequestedAt = ProcessInfo.processInfo.systemUptime - started - pausedDuration
        pipeline.clearRipples()
        try await Task.sleep(for: .milliseconds(400))
        let end = ProcessInfo.processInfo.systemUptime
        pipeline.endCapture(at: end - started)
        // A late SCK callback during stopCapture must not extend the frozen endpoint.
        pipeline.enqueueSampleBuffer(try makeStaticRecordingSample(at: 1_100), type: .screen, effectiveTime: end - started + 1)
        let activeDuration = end - started - pausedDuration
        let finished = await pipeline.finish(totalElapsed: activeDuration)
        let result = try XCTUnwrap(finished)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("weavepivot-recorder-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("static.mp4")
        try result.data.write(to: url)
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration)
        XCTAssertEqual(duration.seconds, activeDuration, accuracy: 0.12)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        let track = try XCTUnwrap(tracks.first)
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        reader.add(output)
        XCTAssertTrue(reader.startReading())
        let context = CIContext()
        var frames: [(time: Double, image: CGImage)] = []
        var lastPTS: CMTime?
        while let sample = output.copyNextSampleBuffer() {
            let pts = CMSampleBufferGetPresentationTimeStamp(sample)
            if let lastPTS { XCTAssertGreaterThan(CMTimeCompare(pts, lastPTS), 0) }
            lastPTS = pts
            let buffer = try XCTUnwrap(CMSampleBufferGetImageBuffer(sample))
            let image = CIImage(cvPixelBuffer: buffer)
            let decoded = try XCTUnwrap(context.createCGImage(image, from: image.extent))
            frames.append((time: pts.seconds, image: decoded))
        }
        XCTAssertEqual(reader.status, .completed)
        let base = try XCTUnwrap(frames.first).image
        let differences = try frames.map { frame in
            (time: frame.time, pixels: try recordingChangedPixelCount(frame.image, comparedTo: base))
        }
        let shortcutDifferences = differences.filter { $0.time < pauseStarted - started + 0.25 }
        let maximumDifference = shortcutDifferences.map(\.pixels).max() ?? 0
        XCTAssertGreaterThan(maximumDifference, 100, "A new shortcut after a static pause must appear in the encoded MP4")
        // The clear request runs asynchronously. A queued refresh can still emit a ripple
        // before the first clean frame. Exclude the final frame explicitly written at stop.
        let beforeStop = differences.filter { $0.time < activeDuration - 0.025 }
        let firstCleanFrame = try XCTUnwrap(beforeStop.firstIndex { $0.time >= clearRequestedAt && $0.pixels < 20 },
                                          "Clearing the ripple must produce a clean frame before finishing")
        let rippleStartedAt = rippleElapsed - pausedDuration
        XCTAssertTrue(beforeStop[..<firstCleanFrame].contains { $0.time >= rippleStartedAt && $0.pixels > 100 },
                      "The ripple must appear in the encoded MP4 before it clears")
        XCTAssertEqual(beforeStop.index(after: firstCleanFrame), beforeStop.endIndex,
                       "Supplemental encoding must stop after the first clean frame")
        XCTAssertLessThan(try XCTUnwrap(differences.last).pixels, 20)
        XCTAssertEqual(result.durationSeconds, activeDuration, accuracy: 0.12)
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        let audioTrack = try XCTUnwrap(audioTracks.first)
        let audioRange = try await audioTrack.load(.timeRange)
        XCTAssertLessThan(audioRange.start.seconds, 0.35, "The first audio packet after resume must already exclude the pause")
    }

    func testQuickRecorderPreservesSourceFrameTimingDespiteCallbackDelay() async throws {
        let pipeline = CaptureQuickRecorderPipeline(
            options: CaptureRecordingOptions(format: .gif, fps: 10), width: 320, height: 240
        ) { _ in }
        defer { pipeline.abortSync() }
        pipeline.enqueueSampleBuffer(try makeStaticRecordingSample(at: 1_000), type: .screen, effectiveTime: 0)
        // The second frame was captured at 200 ms but its callback was delayed to 700 ms.
        pipeline.enqueueSampleBuffer(try makeStaticRecordingSample(at: 1_000.2), type: .screen, effectiveTime: 0.7)
        pipeline.endCapture(at: 1)
        let finished = await pipeline.finish(totalElapsed: 1)
        let result = try XCTUnwrap(finished)
        let source = try XCTUnwrap(CGImageSourceCreateWithData(result.data as CFData, nil))
        XCTAssertEqual(CGImageSourceGetCount(source), 2)
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let gif = properties?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
        let delay = try XCTUnwrap(gif?[kCGImagePropertyGIFUnclampedDelayTime] as? Double)
        XCTAssertEqual(delay, 0.2, accuracy: 0.01, "Encoding must use capture time, preserving audio/video alignment")
    }

    func testQuickRecorderFinishingWhilePausedRetainsTheStaticTail() async throws {
        let started = ProcessInfo.processInfo.systemUptime
        let pipeline = CaptureQuickRecorderPipeline(
            options: CaptureRecordingOptions(format: .mp4, fps: 20), width: 320, height: 240, startUptime: started,
            allowsHardwareEncoding: false
        ) { _ in }
        defer { pipeline.abortSync() }
        try pipeline.prepareMP4WriterIfNeeded()
        pipeline.enqueueSampleBuffer(try makeStaticRecordingSample(at: 1_000), type: .screen, effectiveTime: 0)
        try await Task.sleep(for: .milliseconds(350))
        let pauseElapsed = ProcessInfo.processInfo.systemUptime - started
        pipeline.setPaused(true)
        try await Task.sleep(for: .milliseconds(150))
        pipeline.endCapture(at: ProcessInfo.processInfo.systemUptime - started)
        let finished = await pipeline.finish(totalElapsed: pauseElapsed)
        let result = try XCTUnwrap(finished)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("weavepivot-paused-recorder-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("paused.mp4")
        try result.data.write(to: url)
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration)
        XCTAssertEqual(duration.seconds, pauseElapsed, accuracy: 0.08)
        XCTAssertEqual(result.durationSeconds, pauseElapsed, accuracy: 0.02)
    }

    func testQuickRecorderLatePreResumeFrameCannotReplaceOverlayBackground() async throws {
        let started = ProcessInfo.processInfo.systemUptime
        let sourceStarted = 1_000.0
        let firstFrame = expectation(description: "Recorder accepts the first frame")
        let pauseFrame = expectation(description: "Recorder appends the pause boundary frame")
        let overlayFrames = expectation(description: "Recorder appends two overlay frames after resuming")
        let pipeline = CaptureQuickRecorderPipeline(
            options: CaptureRecordingOptions(format: .gif, fps: 10), width: 320, height: 240, startUptime: started,
            nowUptime: started, hostClockTime: CMTime(seconds: sourceStarted, preferredTimescale: 60_000)
        ) { count in
            switch count {
            case 1: firstFrame.fulfill()
            case 2: pauseFrame.fulfill()
            case 5: overlayFrames.fulfill()
            default: break
            }
        }
        defer { pipeline.cancelAndDiscard() }
        pipeline.enqueueSampleBuffer(try makeStaticRecordingSample(at: sourceStarted), type: .screen, effectiveTime: 0)
        guard await XCTWaiter.fulfillment(of: [firstFrame], timeout: 5) == .completed else {
            return XCTFail("No initial GIF frame was accepted")
        }
        let pauseStarted = ProcessInfo.processInfo.systemUptime
        pipeline.setPaused(true)
        guard await XCTWaiter.fulfillment(of: [pauseFrame], timeout: 5) == .completed else {
            return XCTFail("No GIF pause boundary frame was accepted")
        }
        let greenElapsed = ProcessInfo.processInfo.systemUptime - started
        pipeline.enqueueSampleBuffer(
            try makeStaticRecordingSample(at: sourceStarted + greenElapsed, red: 20, green: 180, blue: 30),
            type: .screen, effectiveTime: greenElapsed
        )
        // Leave room for a distinct source timestamp within the paused interval.
        try await Task.sleep(for: .milliseconds(20))
        let resumeTime = ProcessInfo.processInfo.systemUptime
        pipeline.setPaused(false)
        // Captured later than the last cached frame but before resume: this callback
        // must neither encode nor overwrite the background used for later key frames.
        let staleElapsed = (greenElapsed + resumeTime - started) * 0.5
        pipeline.enqueueSampleBuffer(
            try makeStaticRecordingSample(at: sourceStarted + staleElapsed, red: 220, green: 20, blue: 30),
            type: .screen, effectiveTime: ProcessInfo.processInfo.systemUptime - started
        )
        pipeline.appendRipple(CaptureRecordingClickRipple(
            normalizedPoint: CGPoint(x: 0.5, y: 0.5), timestamp: ProcessInfo.processInfo.systemUptime - started
        ))
        guard await XCTWaiter.fulfillment(of: [overlayFrames], timeout: 5) == .completed else {
            return XCTFail("The recorder did not append both GIF overlay frames after resume")
        }
        let end = ProcessInfo.processInfo.systemUptime
        pipeline.endCapture(at: end - started)
        let finished = await pipeline.finish(totalElapsed: end - started - (resumeTime - pauseStarted))
        let result = try XCTUnwrap(finished)
        let source = try XCTUnwrap(CGImageSourceCreateWithData(result.data as CFData, nil))
        var greenFrames = 0
        var redFrames = 0
        for index in 0..<CGImageSourceGetCount(source) {
            let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, index, nil))
            let pixel = try XCTUnwrap(CapturePrecisionInstrumentEngine.sampleRGBA(in: image, normalizedPoint: CGPoint(x: 0.1, y: 0.1)))
            if Int(pixel.green) > Int(pixel.red) + 80 { greenFrames += 1 }
            if Int(pixel.red) > Int(pixel.green) + 80 { redFrames += 1 }
        }
        XCTAssertGreaterThan(greenFrames, 2, "Frames captured while paused must remain available after resume")
        XCTAssertEqual(redFrames, 0, "A late pre-resume frame must never become the background of a new overlay")
    }

    func testQuickRecorderGIFFrameLimitCannotRetainAnOverlay() async throws {
        let pipeline = CaptureQuickRecorderPipeline(
            options: CaptureRecordingOptions(format: .gif, fps: 10, maxGIFFrames: 30), width: 320, height: 240
        ) { _ in }
        defer { pipeline.abortSync() }
        // A burst with deterministic source timestamps fills the bounded GIF buffer
        // while a badge is still visible; the extra source frame must erase it.
        pipeline.setLatestKeystroke(CaptureRecordingKeystrokeBadge(label: "⌘K", timestamp: 2.7))
        for index in 0...30 {
            let elapsed = Double(index) * 0.101
            pipeline.enqueueSampleBuffer(try makeStaticRecordingSample(at: 1_000 + elapsed), type: .screen, effectiveTime: elapsed)
        }
        pipeline.endCapture(at: 3.2)
        let finished = await pipeline.finish(totalElapsed: 3.2)
        let result = try XCTUnwrap(finished)
        let source = try XCTUnwrap(CGImageSourceCreateWithData(result.data as CFData, nil))
        XCTAssertEqual(CGImageSourceGetCount(source), 30)
        let first = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let last = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 29, nil))
        XCTAssertLessThan(try recordingChangedPixelCount(last, comparedTo: first), 10)
    }

    func testQuickRecorderCancelStopsPendingOverlayRefresh() async throws {
        let started = ProcessInfo.processInfo.systemUptime
        let counter = OSAllocatedUnfairLock(initialState: 0)
        let pipeline = CaptureQuickRecorderPipeline(
            options: CaptureRecordingOptions(format: .gif, fps: 10), width: 320, height: 240, startUptime: started
        ) { count in counter.withLock { $0 = count } }
        pipeline.enqueueSampleBuffer(try makeStaticRecordingSample(at: 1_000), type: .screen, effectiveTime: 0)
        try await Task.sleep(for: .milliseconds(100))
        pipeline.setLatestKeystroke(CaptureRecordingKeystrokeBadge(label: "⌘K", timestamp: ProcessInfo.processInfo.systemUptime - started))
        try await Task.sleep(for: .milliseconds(150))
        pipeline.abortSync()
        let count = counter.withLock { $0 }
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(counter.withLock { $0 }, count)
        let result = await pipeline.finish(totalElapsed: ProcessInfo.processInfo.systemUptime - started)
        XCTAssertNil(result, "Cancellation must discard the cached source and encoded GIF frames")
    }

    func makeStaticRecordingSample(at seconds: Double, red: UInt8 = 26, green: UInt8 = 26, blue: UInt8 = 30) throws -> SendableSampleBufferBox {
        var buffer: CVPixelBuffer?
        XCTAssertEqual(CVPixelBufferCreate(kCFAllocatorDefault, 320, 240, kCVPixelFormatType_32BGRA, nil, &buffer), kCVReturnSuccess)
        let pixelBuffer = try XCTUnwrap(buffer)
        CVPixelBufferLockBaseAddress(pixelBuffer, [])
        let address = try XCTUnwrap(CVPixelBufferGetBaseAddress(pixelBuffer))
        let pixels = address.assumingMemoryBound(to: UInt8.self)
        let stride = CVPixelBufferGetBytesPerRow(pixelBuffer)
        for y in 0..<240 {
            for x in 0..<320 {
                let offset = y * stride + x * 4
                pixels[offset] = blue
                pixels[offset + 1] = green
                pixels[offset + 2] = red
                pixels[offset + 3] = 255
            }
        }
        CVPixelBufferUnlockBaseAddress(pixelBuffer, [])
        var description: CMVideoFormatDescription?
        XCTAssertEqual(CMVideoFormatDescriptionCreateForImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: pixelBuffer, formatDescriptionOut: &description), noErr)
        var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: CMTime(seconds: seconds, preferredTimescale: 60_000), decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        XCTAssertEqual(CMSampleBufferCreateReadyWithImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: pixelBuffer, formatDescription: try XCTUnwrap(description), sampleTiming: &timing, sampleBufferOut: &sample), noErr)
        return SendableSampleBufferBox(buffer: try XCTUnwrap(sample))
    }

    func makeRecordingAudioSample(at seconds: Double) throws -> SendableSampleBufferBox {
        var format = AudioStreamBasicDescription(
            mSampleRate: 48_000, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked,
            mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4,
            mChannelsPerFrame: 2, mBitsPerChannel: 16, mReserved: 0
        )
        var description: CMAudioFormatDescription?
        XCTAssertEqual(CMAudioFormatDescriptionCreate(allocator: kCFAllocatorDefault, asbd: &format, layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &description), noErr)
        var block: CMBlockBuffer?
        let byteCount = 4_800 * 4
        XCTAssertEqual(CMBlockBufferCreateWithMemoryBlock(allocator: kCFAllocatorDefault, memoryBlock: nil, blockLength: byteCount, blockAllocator: kCFAllocatorDefault, customBlockSource: nil, offsetToData: 0, dataLength: byteCount, flags: 0, blockBufferOut: &block), noErr)
        let data = try XCTUnwrap(block)
        XCTAssertEqual(CMBlockBufferFillDataBytes(with: 0, blockBuffer: data, offsetIntoDestination: 0, dataLength: byteCount), noErr)
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 48_000), presentationTimeStamp: CMTime(seconds: seconds, preferredTimescale: 60_000), decodeTimeStamp: .invalid)
        var size = 4
        var sample: CMSampleBuffer?
        XCTAssertEqual(CMSampleBufferCreateReady(allocator: kCFAllocatorDefault, dataBuffer: data, formatDescription: try XCTUnwrap(description), sampleCount: 4_800, sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleSizeEntryCount: 1, sampleSizeArray: &size, sampleBufferOut: &sample), noErr)
        return SendableSampleBufferBox(buffer: try XCTUnwrap(sample))
    }

    func recordingChangedPixelCount(_ image: CGImage, comparedTo base: CGImage) throws -> Int {
        func pixels(_ source: CGImage) throws -> [UInt8] {
            let context = try XCTUnwrap(CGContext(data: nil, width: source.width, height: source.height, bitsPerComponent: 8, bytesPerRow: source.width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(source, in: CGRect(x: 0, y: 0, width: source.width, height: source.height))
            return Array(UnsafeBufferPointer(start: try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self), count: source.width * source.height * 4))
        }
        let actual = try pixels(image)
        let reference = try pixels(base)
        return stride(from: 0, to: min(actual.count, reference.count), by: 4).filter { index in
            (0..<3).contains { abs(Int(actual[index + $0]) - Int(reference[index + $0])) > 15 }
        }.count
    }

    func testQuickRecorderOverlaysClickRipplesKeystrokesAndGIFHeadTailTrimmer() throws {
        // 1. Options & conflict-free 6th shortcut registration (`⌃⇧⌘7`)
        let gifOpts = CaptureRecordingOptions(format: .gif, fps: 30)
        XCTAssertEqual(gifOpts.effectiveFPS, 10)
        let mp4Opts = CaptureRecordingOptions(format: .mp4, fps: 30)
        XCTAssertEqual(mp4Opts.effectiveFPS, 30)

        let defaults = GlobalShortcutAction.allCases.map(\.defaultCombination)
        XCTAssertEqual(Set(defaults).count, defaults.count)
        XCTAssertEqual(GlobalShortcutAction.captureQuickRecord.ownerPluginID, CapturePlugin.pluginID)

        // 2. Click ripple & keystroke badge lifecycle + privacy guard (plain typing suppressed)
        let ripple = CaptureRecordingClickRipple(normalizedPoint: CGPoint(x: 0.5, y: 0.5), timestamp: 1.0)
        XCTAssertNil(ripple.progress(at: 0.5))
        XCTAssertNotNil(ripple.progress(at: 1.2))
        XCTAssertGreaterThan(ripple.opacity(at: 1.1), ripple.opacity(at: 1.4))
        XCTAssertNil(ripple.progress(at: 2.0))

        XCTAssertEqual(
            CaptureRecordingKeystrokeBadge.formatKeystroke(characters: "c", modifiers: [.command], keyCode: 8),
            "⌘C"
        )
        XCTAssertEqual(
            CaptureRecordingKeystrokeBadge.formatKeystroke(characters: nil, modifiers: [], keyCode: 36),
            "⏎"
        )
        // Plain typing without primary modifier must NOT leak into overlay bubbles
        XCTAssertNil(
            CaptureRecordingKeystrokeBadge.formatKeystroke(characters: "p", modifiers: [], keyCode: 35)
        )

        // 3. Overlay compositor draws ripple & keystroke pill visibly onto frame
        let cs = CGColorSpaceCreateDeviceRGB()
        let ctx = try XCTUnwrap(CGContext(
            data: nil, width: 240, height: 160, bitsPerComponent: 8, bytesPerRow: 240 * 4,
            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        ctx.setFillColor(CGColor(red: 0.1, green: 0.1, blue: 0.12, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: 240, height: 160))
        let baseFrame = try XCTUnwrap(ctx.makeImage())

        let composited = CaptureRecordingOverlayCompositor.composite(
            frame: baseFrame,
            at: 1.15,
            ripples: [ripple],
            keystroke: CaptureRecordingKeystrokeBadge(label: "⇧⌘6", timestamp: 1.0)
        )
        let centerPixel = try XCTUnwrap(CapturePrecisionInstrumentEngine.sampleRGBA(in: composited, normalizedPoint: CGPoint(x: 0.5, y: 0.5)))
        XCTAssertGreaterThan(Int(centerPixel.green), 40)

        // 4. Native ImageIO GIF head/tail frame trimmer
        let frames = (0..<10).map { _ in (image: baseFrame, delaySeconds: 0.1) }
        let fullGIF = try XCTUnwrap(CaptureDiffCurtainEngine.encodeAnimatedGIF(frames: frames, maxDimension: 320))
        let fullSrc = try XCTUnwrap(CGImageSourceCreateWithData(fullGIF as CFData, nil))
        XCTAssertEqual(CGImageSourceGetCount(fullSrc), 10)

        let trimmedGIF = try XCTUnwrap(
            CaptureRecordingTrimmer.trimGIF(
                data: fullGIF,
                range: CaptureRecordingTrimRange(startFraction: 0.2, endFraction: 0.7)
            )
        )
        let trimmedSrc = try XCTUnwrap(CGImageSourceCreateWithData(trimmedGIF as CFData, nil))
        let trimmedCount = CGImageSourceGetCount(trimmedSrc)
        XCTAssertGreaterThanOrEqual(trimmedCount, 4)
        XCTAssertLessThanOrEqual(trimmedCount, 6)
    }

    /// Regression for `F-02` (`CMT-12`): Smart Redact must catch both clean API keys and Vision OCR
    /// spellcheck-corrupted tokens (`SK-test..123456789Q...`) without false-positiving on normal prose.
    func testSmartRedactCatchesOCRNoisySecretTokensWithoutFalsePositives() {
        let cleanHits = CaptureSmartRedactEngine.detectSensitiveSpans(
            in: "API Key: sk-test_1234567890abcdefghijklmnop"
        )
        XCTAssertEqual(cleanHits.count, 1)
        XCTAssertEqual(cleanHits.first?.category, .secretToken)

        // Exact Vision OCR output observed in 2026-12-01 test report when red spellcheck underline touched `_`
        let noisyHits = CaptureSmartRedactEngine.detectSensitiveSpans(
            in: "Fake Key: SK-test..123456789QabcdetghiikImnop"
        )
        XCTAssertEqual(noisyHits.count, 1)
        XCTAssertEqual(noisyHits.first?.category, .secretToken)

        let ghHits = CaptureSmartRedactEngine.detectSensitiveSpans(
            in: "Token ghp.1234567890abcdef12345678"
        )
        XCTAssertEqual(ghHits.count, 1)
        XCTAssertEqual(ghHits.first?.category, .secretToken)

        // Normal hyphenated identifiers/filenames must NOT false-positive
        let benignHits = CaptureSmartRedactEngine.detectSensitiveSpans(
            in: "desk-grid-layout-component and capture-studio-preview-surface"
        )
        XCTAssertTrue(benignHits.isEmpty, "Unexpected false positive on benign text: \(benignHits)")
    }

    /// Regression for `F-03` (`CMT-16`): Strictly offline translation infers `zh-Hans ↔ en` locally with zero network calls.
    func testOfflineTranslationLanguagePairInferenceAndEmptyGuard() async {
        let zhPair = CaptureOfflineTranslationEngine.inferLanguagePair(for: "青玉织枢离线截图工作台")
        XCTAssertEqual(zhPair.sourceCode, "zh-Hans")
        XCTAssertEqual(zhPair.targetCode, "en")

        let enPair = CaptureOfflineTranslationEngine.inferLanguagePair(for: "WeavePivot offline capture studio")
        XCTAssertEqual(enPair.sourceCode, "en")
        XCTAssertEqual(enPair.targetCode, "zh-Hans")

        let emptyOutcome = await CaptureOfflineTranslationEngine.translateStrictlyOffline("   \n  ")
        if case .failed = emptyOutcome {
            // expected
        } else {
            XCTFail("Expected .failed for blank text, got \(emptyOutcome)")
        }
        let sameLanguage = await CaptureOfflineTranslationEngine.translateStrictlyOffline(
            "Synthetic OCR text", sourceCode: "en", targetCode: "en"
        )
        XCTAssertEqual(sameLanguage, .unsupportedLanguagePair(sourceCode: "en", targetCode: "en"))
    }

    /// Regression for `F-04` & `O-01` (`CMT-15`): Jade Pinning preserves zoomScale, opacity, and frame across close & reopen,
    /// and resolves localized accessibility keys cleanly.
    @MainActor
    func testJadePinOverlayManagerPreservesZoomOpacityAndFrameOnReopen() throws {
        let cs = CGColorSpaceCreateDeviceRGB()
        let ctx = try XCTUnwrap(CGContext(
            data: nil, width: 320, height: 200, bitsPerComponent: 8, bytesPerRow: 320 * 4,
            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        ctx.setFillColor(CGColor(red: 0.2, green: 0.6, blue: 0.5, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: 320, height: 200))
        let cg = try XCTUnwrap(ctx.makeImage())
        let img = NSImage(cgImage: cg, size: NSSize(width: 320, height: 200))

        let manager = JadePinOverlayManager(localize: { key in "L:\(key)" })
        let id = UUID()
        manager.pin(assetID: id, payload: .image(img), presentWindow: false)

        let expectedFrame = CGRect(x: 240, y: 180, width: 720, height: 450)
        let customState = JadePinnedWindowRestoreState(zoomScale: 2.25, opacity: 0.65, frame: expectedFrame)
        manager.applyRestoreState(customState, to: id)

        manager.unpin(assetID: id)
        XCTAssertFalse(manager.isHeld(id))
        XCTAssertTrue(manager.canReopenLastClosed)

        XCTAssertTrue(manager.reopenLastClosed(presentWindow: false))
        let restored = try XCTUnwrap(manager.restoreState(for: id))
        XCTAssertEqual(restored.zoomScale, 2.25, accuracy: 0.001)
        XCTAssertEqual(restored.opacity, 0.65, accuracy: 0.001)
        XCTAssertEqual(restored.frame.size.width, expectedFrame.size.width, accuracy: 1.0)
        XCTAssertEqual(restored.frame.size.height, expectedFrame.size.height, accuracy: 1.0)

        manager.dismissAll()
    }

    private final class CountingPinTranslator: OfflineTranslationProviding, @unchecked Sendable {
        private let lock = NSLock()
        var singleCallCount = 0
        var batchCallCount = 0

        func supportedLanguageCodes() async -> [String] { ["en", "zh-Hans"] }

        func inferLanguagePair(
            for text: String,
            preferredTargetCode: String?,
            systemPreferredLanguages: [String]
        ) -> (sourceCode: String, targetCode: String) {
            ("en", "zh-Hans")
        }

        func translateStrictlyOffline(
            _ text: String,
            sourceCode: String?,
            targetCode: String?,
            outputMode: OfflineTranslationOutputMode
        ) async -> OfflineTranslationOutcome {
            lock.withLock { singleCallCount += 1 }
            return .translated(text: "译:\(text)", sourceCode: "en", targetCode: "zh-Hans")
        }

        func translateBatchStrictlyOffline(
            _ texts: [String],
            sourceCode: String?,
            targetCode: String?
        ) async -> [OfflineTranslationOutcome] {
            lock.withLock { batchCallCount += 1 }
            return texts.map { .translated(text: "译:\($0)", sourceCode: "en", targetCode: "zh-Hans") }
        }
    }

    @MainActor
    func testJadePinOverlayManagerSupportsBilingualToggleAndCacheForTextAndImagePins() async throws {
        let translator = CountingPinTranslator()
        let manager = JadePinOverlayManager(localize: { $0 })
        manager.translationService = translator
        manager.imageBlockDetector = { _ in
            [
                ImageOCRTextBlock(
                    text: "Offline pin text",
                    normalizedRect: CGRect(x: 0.1, y: 0.2, width: 0.7, height: 0.12),
                    backgroundRGBA: WeaveRGBA(hex: 0x182022)
                )
            ]
        }

        // 1. Text pin bilingual toggle + cache reuse.
        let textID = UUID()
        manager.pin(
            assetID: textID,
            payload: .text(title: "Note", body: "Hello Jade Pin", onCopy: { _ in }),
            presentWindow: false
        )
        XCTAssertEqual(manager.activeDisplayedText(for: textID), "Hello Jade Pin")
        XCTAssertFalse(manager.isTranslationActive(for: textID))

        manager.toggleTranslation(for: textID)
        let deadline1 = ContinuousClock.now + .seconds(2)
        while !manager.isTranslationActive(for: textID), ContinuousClock.now < deadline1 {
            try await Task.sleep(for: .milliseconds(15))
        }
        XCTAssertTrue(manager.isTranslationActive(for: textID))
        XCTAssertEqual(manager.activeDisplayedText(for: textID), "译:Hello Jade Pin")
        XCTAssertEqual(translator.singleCallCount, 1)

        // Instant toggle off & back on reuses cache with zero extra calls.
        manager.toggleTranslation(for: textID)
        XCTAssertFalse(manager.isTranslationActive(for: textID))
        XCTAssertEqual(manager.activeDisplayedText(for: textID), "Hello Jade Pin")
        manager.toggleTranslation(for: textID)
        XCTAssertTrue(manager.isTranslationActive(for: textID))
        XCTAssertEqual(manager.activeDisplayedText(for: textID), "译:Hello Jade Pin")
        XCTAssertEqual(translator.singleCallCount, 1)

        // 2. Image pin in-place block overlay toggle + cache reuse.
        let cs = CGColorSpaceCreateDeviceRGB()
        let ctx = try XCTUnwrap(CGContext(
            data: nil, width: 120, height: 80, bitsPerComponent: 8, bytesPerRow: 120 * 4,
            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        let cg = try XCTUnwrap(ctx.makeImage())
        let img = NSImage(cgImage: cg, size: NSSize(width: 120, height: 80))
        let imgID = UUID()
        manager.pin(assetID: imgID, payload: .image(img), presentWindow: false)

        manager.toggleTranslation(for: imgID)
        let deadline2 = ContinuousClock.now + .seconds(2)
        while !manager.isTranslationActive(for: imgID), ContinuousClock.now < deadline2 {
            try await Task.sleep(for: .milliseconds(15))
        }
        XCTAssertTrue(manager.isTranslationActive(for: imgID))
        XCTAssertEqual(manager.activeTranslatedBlockCount(for: imgID), 1)
        XCTAssertEqual(translator.batchCallCount, 1)

        manager.toggleTranslation(for: imgID)
        XCTAssertFalse(manager.isTranslationActive(for: imgID))
        manager.toggleTranslation(for: imgID)
        XCTAssertTrue(manager.isTranslationActive(for: imgID))
        XCTAssertEqual(translator.batchCallCount, 1)

        manager.dismissAll()
    }

    /// Verifies Song-Porcelain Gallery Frame's lower-right Vermilion Seal uses the optically-aligned
    /// pure-vector Han Miuzhuan `織` cinnabar seal (`汉印满白文 · 缪篆「織」字朱砂印章`) matching Song Scroll Painting.
    func testGalleryFrameHanMiuzhuanZhiSealRendersCinnabarAndIvoryIntaglioStrokes() throws {
        let cs = CGColorSpaceCreateDeviceRGB()
        let ctx = try XCTUnwrap(CGContext(
            data: nil, width: 1280, height: 800, bitsPerComponent: 8, bytesPerRow: 1280 * 4,
            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        ctx.setFillColor(CGColor(red: 0.14, green: 0.22, blue: 0.20, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: 1280, height: 800))
        let src = try XCTUnwrap(ctx.makeImage())

        let config = CaptureGalleryFrameConfig(
            isEnabled: true,
            backdrop: .xuanPaperInk,
            aspectPreset: .auto,
            windowChrome: .minimalMacOS,
            autoBalancePadding: false,
            showsVermilionSeal: true
        )
        let framed = try XCTUnwrap(CaptureGalleryFrameRenderer.render(image: src, config: config))

        // Crop bottom-right 96×96 px around the lower-right outer-margin seal
        let cropSize = min(96, min(framed.width, framed.height))
        let cropRect = CGRect(
            x: framed.width - cropSize,
            y: framed.height - cropSize,
            width: cropSize,
            height: cropSize
        )
        let corner = try XCTUnwrap(framed.cropping(to: cropRect))

        var cinnabarPixels = 0
        var ivoryGlyphPixels = 0
        let sampleGrid = 36
        for gy in 0..<sampleGrid {
            for gx in 0..<sampleGrid {
                let pt = CGPoint(x: (Double(gx) + 0.5) / Double(sampleGrid), y: (Double(gy) + 0.5) / Double(sampleGrid))
                if let px = CapturePrecisionInstrumentEngine.sampleRGBA(in: corner, normalizedPoint: pt) {
                    if Int(px.red) > 135 && Int(px.green) < 75 && Int(px.blue) < 60 {
                        cinnabarPixels += 1
                    } else if Int(px.red) > 225 && Int(px.green) > 215 && Int(px.blue) > 200 {
                        ivoryGlyphPixels += 1
                    }
                }
            }
        }
        XCTAssertGreaterThan(cinnabarPixels, 80, "Expected rich cinnabar seal field in lower-right corner")
        XCTAssertGreaterThan(ivoryGlyphPixels, 15, "Expected crisp paper-ivory Miuzhuan `織` intaglio strokes inside seal")

        if let outputDir = ProcessInfo.processInfo.environment["JADE_RENDER_PROOF_DIR"], !outputDir.isEmpty {
            let dirURL = URL(fileURLWithPath: outputDir, isDirectory: true)
            try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
            if let png = try? SystemScreenCaptureBroker.encodePNG(from: corner) {
                try png.write(to: dirURL.appendingPathComponent("gallery-frame-han-zhi-seal.png"), options: .atomic)
            }
        }
    }

    /// Regression for in-place annotation double-click activation & toolbar clipping bugs (`CAP-P1-03`):
    /// verifies first-mouse delivery, non-focus-stealing panel behavior, immediate pass-through toggle,
    /// stationary main toolbar anchoring, and unclipped panel sizing when the contextual style strip expands.
    @MainActor
    func testInlineAnnotationPanelsAcceptFirstMouseAndExpandWithoutClipping() throws {
        let bounds = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let midSelection = CGRect(x: 260, y: 320, width: 800, height: 320)

        // 1. Expanding below selection keeps top edge (`maxY`) stationary so main toolbar buttons never jump under pointer
        let compact = CaptureInlineToolbarGeometry.resolvePlacement(
            selectionRect: midSelection,
            contentSize: CGSize(width: 784, height: 64),
            visibleBounds: bounds
        )
        let expanded = CaptureInlineToolbarGeometry.resolvePlacement(
            selectionRect: midSelection,
            contentSize: CGSize(width: 784, height: 112),
            visibleBounds: bounds
        )
        XCTAssertFalse(compact.dockedAbove)
        XCTAssertFalse(expanded.dockedAbove)
        XCTAssertEqual(compact.frame.maxY, expanded.frame.maxY, accuracy: 1.0)
        XCTAssertGreaterThanOrEqual(expanded.frame.height, 112)
        XCTAssertGreaterThanOrEqual(expanded.frame.width, 784)

        // 2. Near bottom edge flips above selection and keeps bottom edge (`minY`) stationary as style strip expands upward
        let lowSelection = CGRect(x: 260, y: 40, width: 800, height: 300)
        let aboveCompact = CaptureInlineToolbarGeometry.resolvePlacement(
            selectionRect: lowSelection,
            contentSize: CGSize(width: 784, height: 64),
            visibleBounds: bounds
        )
        let aboveExpanded = CaptureInlineToolbarGeometry.resolvePlacement(
            selectionRect: lowSelection,
            contentSize: CGSize(width: 960, height: 116),
            visibleBounds: bounds
        )
        XCTAssertTrue(aboveCompact.dockedAbove)
        XCTAssertTrue(aboveExpanded.dockedAbove)
        XCTAssertEqual(aboveCompact.frame.minY, aboveExpanded.frame.minY, accuracy: 1.0)
        XCTAssertGreaterThanOrEqual(aboveExpanded.frame.width, 960)
        XCTAssertGreaterThanOrEqual(aboveExpanded.frame.height, 116)

        // 3. Live NSPanel instances accept first mouse without stealing key focus and sync mouse pass-through immediately
        let state = CaptureInlineAnnotationState()
        let canvasPanel = CaptureInlineCanvasOverlayPanel(state: state, localize: { $0 })
        let toolbarPanel = CaptureInlineToolbarPanel(
            state: state,
            localize: { $0 },
            onToolChanged: {},
            onCopyAndDone: {},
            onCollectToDesk: {},
            onSave: {},
            onPin: {},
            onOCR: {},
            onCancel: {}
        )
        defer {
            canvasPanel.orderOut(nil)
            toolbarPanel.orderOut(nil)
        }

        XCTAssertTrue(canvasPanel.becomesKeyOnlyIfNeeded)
        XCTAssertTrue(toolbarPanel.becomesKeyOnlyIfNeeded)
        XCTAssertEqual(canvasPanel.contentView?.acceptsFirstMouse(for: nil), true)
        XCTAssertEqual(toolbarPanel.contentView?.acceptsFirstMouse(for: nil), true)

        XCTAssertTrue(canvasPanel.ignoresMouseEvents)
        state.activeTool = .rectangle
        canvasPanel.updateSelectionFrame(midSelection)
        XCTAssertFalse(canvasPanel.ignoresMouseEvents)

        toolbarPanel.reposition(around: midSelection, explicitContentSize: CGSize(width: 820, height: 114))
        XCTAssertGreaterThanOrEqual(toolbarPanel.frame.width, 820)
        XCTAssertGreaterThanOrEqual(toolbarPanel.frame.height, 114)
    }

    /// Regression for circular brush Mosaic/Blur, single-dot Brush/dark-mode Highlighter,
    /// and hollow Rectangle/Ellipse direct handle resizing (`CAP-P1-04`, `CAP-P2-01`).
    func testCircularBrushMosaicBlurDarkHighlighterAndHollowShapeHitAndResize() throws {
        // 1. Build a crisp 320×200 high-contrast checkerboard image on a dark background
        let w = 320, h = 200
        let cs = CGColorSpaceCreateDeviceRGB()
        let ctx = try XCTUnwrap(CGContext(
            data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        ctx.setFillColor(CGColor(red: 0.08, green: 0.10, blue: 0.12, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.setFillColor(CGColor(red: 0.96, green: 0.96, blue: 0.96, alpha: 1.0))
        for y in stride(from: 0, to: h, by: 4) {
            for x in stride(from: 0, to: w, by: 4) where ((x / 4 + y / 4) % 2 == 0) {
                ctx.fill(CGRect(x: x, y: y, width: 4, height: 4))
            }
        }
        let checkerboard = try XCTUnwrap(ctx.makeImage())

        // 2. Circular brush diameter scales monotonically with lineWidthScale
        let dSmall = CaptureAnnotationDocument.redactionBrushDiameter(lineWidthScale: 0.65, canvasMinDimension: 600)
        let dMed = CaptureAnnotationDocument.redactionBrushDiameter(lineWidthScale: 1.0, canvasMinDimension: 600)
        let dLarge = CaptureAnnotationDocument.redactionBrushDiameter(lineWidthScale: 2.25, canvasMinDimension: 600)
        XCTAssertLessThan(dSmall, dMed)
        XCTAssertLessThan(dMed, dLarge)

        // 3. Circular brush Mosaic & Blur only alter pixels under their brush strokes and round-trip cleanly via JSON
        var doc = CaptureAnnotationDocument()
        let mosaicBrush = CaptureAnnotationItem(
            tool: .mosaic,
            startNormalized: CGPoint(x: 0.15, y: 0.25),
            endNormalized: CGPoint(x: 0.45, y: 0.25),
            lineWidthScale: 1.5,
            points: [CGPoint(x: 0.15, y: 0.25), CGPoint(x: 0.30, y: 0.25), CGPoint(x: 0.45, y: 0.25)]
        )
        let blurBrush = CaptureAnnotationItem(
            tool: .blur,
            startNormalized: CGPoint(x: 0.15, y: 0.72),
            endNormalized: CGPoint(x: 0.45, y: 0.72),
            lineWidthScale: 1.5,
            points: [CGPoint(x: 0.15, y: 0.72), CGPoint(x: 0.30, y: 0.72), CGPoint(x: 0.45, y: 0.72)]
        )
        doc.append(mosaicBrush)
        doc.append(blurBrush)

        XCTAssertTrue(mosaicBrush.hitTest(normalizedPoint: CGPoint(x: 0.30, y: 0.25)))
        XCTAssertFalse(mosaicBrush.hitTest(normalizedPoint: CGPoint(x: 0.85, y: 0.85)))
        let movedBrush = mosaicBrush.translated(by: CGPoint(x: 0.1, y: 0.0))
        XCTAssertEqual(movedBrush.points[1].x, 0.40, accuracy: 0.001)

        let json = try XCTUnwrap(doc.encodedJSON())
        let decoded = try XCTUnwrap(CaptureAnnotationDocument.decodeJSON(json))
        XCTAssertEqual(decoded.items.count, 2)
        XCTAssertEqual(decoded.items[0].points.count, 3)

        let renderedRedacted = try XCTUnwrap(doc.render(onto: checkerboard))
        // Untouched corner (0.90, 0.90) stays identical to original checkerboard; brushed centers are blurred/averaged
        let origUntouched = try XCTUnwrap(CapturePrecisionInstrumentEngine.sampleRGBA(in: checkerboard, normalizedPoint: CGPoint(x: 0.90, y: 0.90)))
        let afterUntouched = try XCTUnwrap(CapturePrecisionInstrumentEngine.sampleRGBA(in: renderedRedacted, normalizedPoint: CGPoint(x: 0.90, y: 0.90)))
        XCTAssertEqual(origUntouched, afterUntouched)

        // 4. Highlighter remains vividly visible over a solid dark background (no dark-mode multiply blackout!)
        let darkCtx = try XCTUnwrap(CGContext(
            data: nil, width: 200, height: 120, bitsPerComponent: 8, bytesPerRow: 200 * 4,
            space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        darkCtx.setFillColor(CGColor(red: 0.05, green: 0.06, blue: 0.07, alpha: 1.0))
        darkCtx.fill(CGRect(x: 0, y: 0, width: 200, height: 120))
        let darkImg = try XCTUnwrap(darkCtx.makeImage())

        var hlDoc = CaptureAnnotationDocument()
        hlDoc.append(CaptureAnnotationItem(
            tool: .highlighter,
            startNormalized: CGPoint(x: 0.5, y: 0.5),
            endNormalized: CGPoint(x: 0.5, y: 0.5),
            strokeHex: 0xE6A23C,
            lineWidthScale: 1.5,
            points: [CGPoint(x: 0.5, y: 0.5)] // Single-click dot!
        ))
        let renderedHL = try XCTUnwrap(hlDoc.render(onto: darkImg))
        let centerHL = try XCTUnwrap(CapturePrecisionInstrumentEngine.sampleRGBA(in: renderedHL, normalizedPoint: CGPoint(x: 0.5, y: 0.5)))
        XCTAssertGreaterThan(Int(centerHL.red), 75, "Amber highlighter dot must remain brightly visible over dark backgrounds")

        // 5. Hollow rectangle hits border for dragging, skips empty interior for nested drawing, and resizes cleanly via handle
        let rectItem = CaptureAnnotationItem(
            tool: .rectangle,
            startNormalized: CGPoint(x: 0.2, y: 0.2),
            endNormalized: CGPoint(x: 0.7, y: 0.7),
            fillStyle: .stroke
        )
        XCTAssertTrue(rectItem.hitTest(normalizedPoint: CGPoint(x: 0.2, y: 0.45)))
        XCTAssertFalse(rectItem.hitTest(normalizedPoint: CGPoint(x: 0.45, y: 0.45)))
        let resizedRect = rectItem.resized(handle: .bottomRight, to: CGPoint(x: 0.85, y: 0.82))
        XCTAssertEqual(resizedRect.normalizedBoundingRect.maxX, 0.85, accuracy: 0.001)
        XCTAssertEqual(resizedRect.normalizedBoundingRect.maxY, 0.82, accuracy: 0.001)

        // 6. Text corner handle scales font size (`lineWidthScale`), and Magnifier rim handle scales loupe radius
        let textItem = CaptureAnnotationItem(
            tool: .text,
            startNormalized: CGPoint(x: 0.2, y: 0.2),
            endNormalized: CGPoint(x: 0.2, y: 0.2),
            text: "WeavePivot",
            lineWidthScale: 1.0
        )
        let enlargedText = textItem.resized(handle: .bottomRight, to: CGPoint(x: 0.5, y: 0.34))
        XCTAssertGreaterThan(enlargedText.lineWidthScale, 1.4)

        let magItem = CaptureAnnotationItem(
            tool: .magnifier,
            startNormalized: CGPoint(x: 0.5, y: 0.5),
            endNormalized: CGPoint(x: 0.5, y: 0.5),
            lineWidthScale: 1.0
        )
        let enlargedMag = magItem.resized(handle: .middleRight, to: CGPoint(x: 0.68, y: 0.5), canvasAspectRatio: 1.0)
        XCTAssertGreaterThan(enlargedMag.magnifierRadiusNormalized, magItem.magnifierRadiusNormalized)
    }
}
