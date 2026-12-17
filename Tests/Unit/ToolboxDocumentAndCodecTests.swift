import AppKit
import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import PDFKit
import SwiftUI
import UniformTypeIdentifiers
import XCTest
@testable import WeavePluginKit
@testable import WeaveKernelCore
@testable import WeaveServices
@testable import WeaveFlowEngine
@testable import WeaveDesignSystem
@testable import WeaveArchiveConvertPlugin

final class ToolboxDocumentAndCodecTests: XCTestCase {
    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("WeavePivot-ToolboxP1-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func makeGradientCGImage(width: Int, height: Int, seed: UInt8 = 40) throws -> CGImage {
        var bytes = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let idx = (y * width + x) * 4
                bytes[idx] = UInt8((x * 7 + y * 3 + Int(seed)) % 256)
                bytes[idx + 1] = UInt8((x * 5 + y * 11 + Int(seed) * 2) % 256)
                bytes[idx + 2] = UInt8((x * 13 + y * 2 + Int(seed) * 3) % 256)
                bytes[idx + 3] = 255
            }
        }
        let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let cg: CGImage? = bytes.withUnsafeMutableBytes { ptr in
            guard let base = ptr.baseAddress,
                  let ctx = CGContext(
                      data: base, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                      space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else { return nil }
            return ctx.makeImage()
        }
        return try XCTUnwrap(cg)
    }

    // MARK: - TBX-P1-01: PDF Toolbox

    func testPDFToolboxMergeRotateSplitImagesAndRenderEndToEnd() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let img1 = try makeGradientCGImage(width: 200, height: 120, seed: 10)
        let img2 = try makeGradientCGImage(width: 160, height: 160, seed: 80)
        let img3 = try makeGradientCGImage(width: 120, height: 200, seed: 150)

        let pdfDataA = try XCTUnwrap(ToolboxPDFService.imagesToPDF(images: [img1, img2], title: "DocA"))
        let pdfDataB = try XCTUnwrap(ToolboxPDFService.imagesToPDF(images: [img3], title: "DocB"))

        let urlA = dir.appendingPathComponent("a.pdf")
        let urlB = dir.appendingPathComponent("b.pdf")
        try pdfDataA.write(to: urlA)
        try pdfDataB.write(to: urlB)

        var pages = try ToolboxPDFService.inspectPages(from: urlA)
        pages.append(contentsOf: try ToolboxPDFService.inspectPages(from: urlB))
        XCTAssertEqual(pages.count, 3)
        XCTAssertNotNil(pages[0].thumbnailPNG)

        // Rotate page 1 (90 CW) and reverse order
        pages[1].rotateClockwise()
        let reordered = [pages[2], pages[1], pages[0]]

        let mergedData = try ToolboxPDFService.mergeAndOrganize(pages: reordered)
        let mergedDoc = try XCTUnwrap(PDFDocument(data: mergedData))
        XCTAssertEqual(mergedDoc.pageCount, 3)
        XCTAssertEqual(mergedDoc.page(at: 1)?.rotation, 90)

        // Compressed raster PDF build
        let compressedData = try ToolboxPDFService.mergeAndOrganize(pages: reordered, compressDPI: 72, jpegQuality: 0.6)
        let compressedDoc = try XCTUnwrap(PDFDocument(data: compressedData))
        XCTAssertEqual(compressedDoc.pageCount, 3)

        // Range parsing & split
        let mergedURL = dir.appendingPathComponent("merged.pdf")
        try mergedData.write(to: mergedURL)
        let ranges = ToolboxPDFService.parsePageRanges("1-2， 3", pageCount: 3)
        XCTAssertEqual(ranges, [1...2, 3...3])
        let splits = try ToolboxPDFService.split(url: mergedURL, ranges: ranges)
        XCTAssertEqual(splits.count, 2)
        XCTAssertEqual(PDFDocument(data: splits[0].data)?.pageCount, 2)
        XCTAssertEqual(PDFDocument(data: splits[1].data)?.pageCount, 1)

        // Render PDF pages to PNG & JPEG
        let rendered = try ToolboxPDFService.renderPagesAsImages(url: mergedURL, format: .jpeg, dpi: 72, quality: 0.85)
        XCTAssertEqual(rendered.count, 3)
        XCTAssertTrue(rendered.allSatisfy { !$0.data.isEmpty && $0.pixelWidth > 0 && $0.pixelHeight > 0 })
    }

    // MARK: - TBX-P1-02: Safe ZIP Bidirectional Packer

    func testSafeZipPackerStripsMacJunkAndPreservesDirectoryStructure() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let folder = dir.appendingPathComponent("Project", isDirectory: true)
        let junkDir = folder.appendingPathComponent("__MACOSX", isDirectory: true)
        try FileManager.default.createDirectory(at: junkDir, withIntermediateDirectories: true)

        try Data("hello".utf8).write(to: folder.appendingPathComponent("readme.txt"))
        try Data("junk".utf8).write(to: folder.appendingPathComponent(".DS_Store"))
        try Data("thumbs".utf8).write(to: folder.appendingPathComponent("Thumbs.db"))
        try Data("appledouble".utf8).write(to: folder.appendingPathComponent("._readme.txt"))
        try Data("hidden".utf8).write(to: junkDir.appendingPathComponent("ghost.txt"))

        XCTAssertTrue(ToolboxArchivePacker.isMacJunkName("._readme.txt"))
        let input = folder.appendingPathComponent("readme.txt")
        let missing = folder.appendingPathComponent("moved.txt")
        XCTAssertThrowsError(try ToolboxArchivePacker.pack(urls: [input, missing]))
        XCTAssertThrowsError(try ToolboxArchivePacker.pack(
            urls: [input, missing], policy: ZipSecurityPolicy(maxTotalUncompressedBytes: 4)
        )) { error in
            guard case SafeZipError.securityViolation(let reasons) = error else { return XCTFail("Budget checked too late") }
            XCTAssertEqual(reasons, [.uncompressedBudgetExceeded(bytes: 5, limit: 4)])
        }
        XCTAssertTrue(ToolboxArchivePacker.isMacJunkName(".DS_Store"))
        XCTAssertTrue(ToolboxArchivePacker.isMacJunkName("__MACOSX"))
        XCTAssertFalse(ToolboxArchivePacker.isMacJunkName("readme.txt"))

        let packed = try ToolboxArchivePacker.pack(urls: [folder], archiveBaseName: "CleanPack", excludeMacJunk: true)
        XCTAssertEqual(packed.suggestedFilename, "CleanPack.zip")
        XCTAssertEqual(packed.includedCount, 1)
        XCTAssertGreaterThanOrEqual(packed.skippedJunkCount, 3)

        let report = SafeZipArchiveService().inspect(data: packed.data, archiveName: packed.suggestedFilename)
        XCTAssertTrue(report.isSafe)
        XCTAssertEqual(report.entries.map(\.path), ["Project/readme.txt"])
    }

    // MARK: - TBX-P1-03: OCR Table Extraction

    func testOCRTableExtractionEmitsTSVAndMarkdown() {
        let blocks: [ToolboxOCRBlock] = [
            ToolboxOCRBlock(text: "Module", normalizedRect: CGRect(x: 0.05, y: 0.10, width: 0.2, height: 0.04)),
            ToolboxOCRBlock(text: "Status", normalizedRect: CGRect(x: 0.45, y: 0.10, width: 0.2, height: 0.04)),
            ToolboxOCRBlock(text: "PDF", normalizedRect: CGRect(x: 0.05, y: 0.25, width: 0.2, height: 0.04)),
            ToolboxOCRBlock(text: "Ready", normalizedRect: CGRect(x: 0.45, y: 0.25, width: 0.2, height: 0.04))
        ]
        let tables = ToolboxOCRService.extractTableTSVAndMarkdown(from: blocks)
        XCTAssertEqual(tables?.tsv, "Module\tStatus\nPDF\tReady")
        XCTAssertEqual(tables?.markdown, "| Module | Status |\n| --- | --- |\n| PDF | Ready |")
    }

    // MARK: - TBX-P1-04 & TBX-P1-06: Target-Size Image Compression & Grid Stitch

    func testImageStudioTargetSizeCompressionAndGridStitching() throws {
        let largeCG = try makeGradientCGImage(width: 720, height: 540, seed: 33)
        let pngData = try XCTUnwrap(CaptureFlowImageService.encodePNG(largeCG))
        XCTAssertGreaterThan(pngData.count, 30_000)

        let capped = try ToolboxImageStudioService.convert(
            imageData: pngData,
            sourceName: "hero.png",
            options: ImageConversionOptions(format: .jpeg, compressionQuality: 0.95, maxPixelDimension: nil, stripMetadata: true),
            targetMaxBytes: 18_000
        )
        XCTAssertLessThanOrEqual(capped.data.count, 18_000)
        XCTAssertEqual(capped.format, .jpeg)

        let smallA = try makeGradientCGImage(width: 100, height: 80, seed: 1)
        let smallB = try makeGradientCGImage(width: 100, height: 80, seed: 2)
        let smallC = try makeGradientCGImage(width: 100, height: 80, seed: 3)
        let smallD = try makeGradientCGImage(width: 100, height: 80, seed: 4)

        for layout in ToolboxStitchLayout.allCases {
            let stitched = ToolboxImageStudioService.stitch(
                images: [smallA, smallB, smallC, smallD],
                layout: layout,
                spacing: 10,
                cornerRadius: 8,
                backgroundHex: layout == .grid2x2 ? nil : 0xF4F7F6
            )
            let out = try XCTUnwrap(stitched)
            XCTAssertGreaterThan(out.width, 100)
            XCTAssertGreaterThan(out.height, 80)
        }
    }

    // MARK: - TBX-P1-07: Structured Data JSON / Plist / YAML / CSV

    func testStructuredDataJSONPlistYAMLCSVFormattingAndRoundTrip() throws {
        let sampleJSON = #"[{"name":"WeavePivot","version":2,"offline":true},{"name":"Jade","version":1,"offline":true}]"#
        let pretty = try ToolboxStructuredDataService.formatJSON(sampleJSON, sortedKeys: true)
        XCTAssertTrue(pretty.contains("\n"))
        let minified = try ToolboxStructuredDataService.minifyJSON(pretty)
        XCTAssertFalse(minified.contains("\n"))

        let yaml = try ToolboxStructuredDataService.convert(sampleJSON, from: .json, to: .yaml)
        XCTAssertTrue(yaml.contains("name: WeavePivot"))
        let jsonFromYAML = try ToolboxStructuredDataService.convert(yaml, from: .yaml, to: .json)
        XCTAssertTrue(jsonFromYAML.contains("WeavePivot"))

        let plistXML = try ToolboxStructuredDataService.convert(sampleJSON, from: .json, to: .plistXML)
        XCTAssertTrue(plistXML.contains("<plist"))
        let jsonFromPlist = try ToolboxStructuredDataService.convert(plistXML, from: .plistXML, to: .json)
        XCTAssertTrue(jsonFromPlist.contains("WeavePivot"))

        // Binary plist Data conversion
        let binPlist = try PropertyListSerialization.data(
            fromPropertyList: ["app": "WeavePivot", "native": true],
            format: .binary,
            options: 0
        )
        let jsonFromBinary = try ToolboxStructuredDataService.convertPlistFileData(binPlist, to: .json)
        XCTAssertTrue(jsonFromBinary.contains("WeavePivot"))

        // CSV round-trip
        let csv = try ToolboxStructuredDataService.convert(sampleJSON, from: .json, to: .csv)
        XCTAssertTrue(csv.contains("name,offline,version"))
        let jsonFromCSV = try ToolboxStructuredDataService.convert(csv, from: .csv, to: .json)
        XCTAssertTrue(jsonFromCSV.contains("WeavePivot"))

        // Escape / unescape
        let escaped = ToolboxStructuredDataService.escapeStringLiteral("line1\n\"quoted\"")
        XCTAssertEqual(try ToolboxStructuredDataService.unescapeStringLiteral(escaped), "line1\n\"quoted\"")
    }

    func testStructuredDataJSONToCSVEscapesCRLFCells() throws {
        let crlfInput = #"[{"id":"1","note":"alpha\r\nbeta"},{"id":"2","note":"plain"}]"#
        let csv = try ToolboxStructuredDataService.convert(crlfInput, from: .json, to: .csv)
        XCTAssertTrue(csv.contains("\"alpha\r\nbeta\""), "Cell containing CRLF must be CSV-quoted")

        let roundTrippedJSON = try ToolboxStructuredDataService.convert(csv, from: .csv, to: .json)
        let decoded = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(roundTrippedJSON.utf8)) as? [[String: Any]]
        )
        XCTAssertEqual(decoded.count, 2)
        XCTAssertEqual(decoded.first?["note"] as? String, "alpha\r\nbeta")
    }

    // MARK: - TBX-P1-08: Universal Codec & Image <-> Data URI

    func testUniversalCodecAllAlgorithmsAndImageDataURIRoundTrip() throws {
        let sample = "织枢 WeavePivot & <jade> \"100%\""
        for kind in ToolboxCodecKind.allCases {
            let encoded = ToolboxCodecService.encode(sample, kind: kind)
            XCTAssertNotEqual(encoded, sample)
            let decoded = try ToolboxCodecService.decode(encoded, kind: kind)
            XCTAssertEqual(decoded, sample, "Round-trip failed for \(kind)")
        }

        let cg = try makeGradientCGImage(width: 48, height: 32, seed: 7)
        let png = try XCTUnwrap(CaptureFlowImageService.encodePNG(cg))
        let dataURI = ToolboxCodecService.imageDataToDataURI(png, fileExtension: "png")
        XCTAssertTrue(dataURI.hasPrefix("data:image/png;base64,"))

        let decodedImg = try ToolboxCodecService.decodeImageDataURIOrBase64(dataURI)
        XCTAssertEqual(decodedImg.pixelWidth, 48)
        XCTAssertEqual(decodedImg.pixelHeight, 32)
        XCTAssertEqual(decodedImg.mimeType, "image/png")
        XCTAssertEqual(decodedImg.data, png)
    }

    // MARK: - TBX-P1-09: Offline JWT Inspector & HMAC Verification

    func testJWTInspectorOfflineDecodeExpiryAndLocalHMACVerification() throws {
        func b64URL(_ data: Data) -> String {
            data.base64EncodedString()
                .replacingOccurrences(of: "+", with: "-")
                .replacingOccurrences(of: "/", with: "_")
                .replacingOccurrences(of: "=", with: "")
        }
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let header = Data(#"{"alg":"HS256","typ":"JWT"}"#.utf8)
        let payload = Data(#"{"sub":"user-42","iat":1799999000,"exp":1800003600}"#.utf8)
        let signingInput = "\(b64URL(header)).\(b64URL(payload))"
        let secret = "synthetic-test-hmac-secret-only"
        let mac = HMAC<SHA256>.authenticationCode(for: Data(signingInput.utf8), using: SymmetricKey(data: Data(secret.utf8)))
        let token = "\(signingInput).\(b64URL(Data(mac)))"

        XCTAssertTrue(ToolboxJWTService.looksLikeJWT("Bearer \(token)"))

        let valid = try ToolboxJWTService.decode("Bearer \(token)", hmacSecret: secret, now: now)
        XCTAssertEqual(valid.algorithm, "HS256")
        XCTAssertEqual(valid.signatureStatus, .valid)
        if case .valid(let remaining) = valid.expiryStatus {
            XCTAssertEqual(remaining, 3600, accuracy: 1.0)
        } else {
            XCTFail("Expected valid expiry status")
        }

        let badSig = try ToolboxJWTService.decode(token, hmacSecret: "wrong-secret", now: now)
        XCTAssertEqual(badSig.signatureStatus, .invalid)

        let expired = try ToolboxJWTService.decode(token, hmacSecret: nil, now: Date(timeIntervalSince1970: 1_800_010_000))
        if case .expired = expired.expiryStatus { } else {
            XCTFail("Expected expired status")
        }

        XCTAssertThrowsError(try ToolboxJWTService.decode("not-a-jwt"))
    }

    // MARK: - TBX-P1-10: Offline Text Privacy Redactor

    func testTextRedactorSanitizesSecretsJWTEmailPhoneIPCardAndCustomRegex() {
        let log = """
        API_KEY=sk-test_1234567890abcdefghijklmnop
        user=dev.sample@example.com phone=13812345678 ip=192.168.10.25
        card=4111-1111-1111-1111 project=INTERNAL-998877
        """
        let res = ToolboxTextRedactorService.redact(
            log,
            categories: Set(ToolboxRedactCategory.allCases),
            style: .taggedPlaceholder,
            customPatterns: [#"\bINTERNAL-[0-9]{6}\b"#]
        )
        XCTAssertGreaterThanOrEqual(res.totalRedacted, 6)
        XCTAssertFalse(res.sanitizedText.contains("sk-test_1234567890"))
        XCTAssertFalse(res.sanitizedText.contains("dev.sample@example.com"))
        XCTAssertFalse(res.sanitizedText.contains("13812345678"))
        XCTAssertFalse(res.sanitizedText.contains("192.168.10.25"))
        XCTAssertFalse(res.sanitizedText.contains("4111-1111-1111-1111"))
        XCTAssertFalse(res.sanitizedText.contains("INTERNAL-998877"))
        XCTAssertTrue(res.sanitizedText.contains("[REDACTED_EMAIL]"))
        XCTAssertTrue(res.sanitizedText.contains("[REDACTED_CUSTOM]"))

        let masked = ToolboxTextRedactorService.redact("contact dev.sample@example.com", style: .maskedKeepEnds)
        XCTAssertTrue(masked.sanitizedText.contains("dev***om"))
    }

    // MARK: - TBX-P1-11: QR & Barcode Generation + Vision Decode Round-Trip

    func testQRBarcodeGenerationAndOfflineVisionDecodeRoundTrip() async throws {
        let urlPayload = "https://weavepivot.example/toolbox"
        let qrCG = try XCTUnwrap(ToolboxBarcodeService.generate(
            payload: urlPayload,
            symbology: .qrCode,
            correctionLevel: .high,
            foregroundHex: 0x102924,
            backgroundHex: 0xFFFFFF,
            pixelSize: 384
        ))
        XCTAssertGreaterThanOrEqual(qrCG.width, 384)

        let decoded = await ToolboxBarcodeService.decode(in: qrCG)
        XCTAssertEqual(decoded.first?.payload, urlPayload)
        if case .webURL(let decodedURL) = decoded.first?.actionKind {
            XCTAssertEqual(decodedURL.absoluteString, urlPayload)
        } else {
            XCTFail("Expected webURL classification")
        }

        let wifi = ToolboxBarcodeService.buildWiFiPayload(ssid: "Celadon;Lab", password: "pass:123", security: "WPA", hidden: false)
        XCTAssertEqual(wifi, #"WIFI:T:WPA;S:Celadon\;Lab;P:pass\:123;H:false;;"#)

        let barCG = ToolboxBarcodeService.generate(payload: "WEAVE-2026", symbology: .code128, pixelSize: 360)
        XCTAssertNotNil(barCG)
    }

    // MARK: - TBX-P1-12: Color Workbench Formats, WCAG/APCA & OKLCH Shades

    func testColorWorkbenchParsingAllFormatsWCAGAPCAAndOKLCHShades() throws {
        let hexColor = try XCTUnwrap(ToolboxColorWorkbenchService.parseColor("#4FB08E"))
        let rgbColor = try XCTUnwrap(ToolboxColorWorkbenchService.parseColor("rgb(79, 176, 142)"))
        XCTAssertEqual(hexColor.hex, rgbColor.hex)

        let hslColor = try XCTUnwrap(ToolboxColorWorkbenchService.parseColor("hsl(159, 38%, 50%)"))
        XCTAssertEqual(hslColor.red, 79, accuracy: 4)

        let oklchString = AssetContextDetector.oklchColorString(for: hexColor)
        let roundTripped = try XCTUnwrap(ToolboxColorWorkbenchService.parseColor(oklchString))
        XCTAssertEqual(Int(roundTripped.red), Int(hexColor.red), accuracy: 3)
        XCTAssertEqual(Int(roundTripped.green), Int(hexColor.green), accuracy: 3)
        XCTAssertEqual(Int(roundTripped.blue), Int(hexColor.blue), accuracy: 3)

        let bw = ToolboxColorWorkbenchService.contrast(foreground: WeaveRGBA(hex: 0x000000), background: WeaveRGBA(hex: 0xFFFFFF))
        XCTAssertEqual(bw.wcagRatio, 21.0, accuracy: 0.05)
        XCTAssertEqual(bw.wcagGrade, "AAA")
        XCTAssertTrue(bw.passesAPCABody)

        let shades = ToolboxColorWorkbenchService.generateShades(for: hexColor)
        XCTAssertEqual(shades.count, 9)
        XCTAssertGreaterThan(shades.first!.rgba.relativeLuminance, shades.last!.rgba.relativeLuminance)
    }

    // MARK: - TBX-P1-00: Context Recommender, Mist Guard & Style B UI Rendering

    func testClipboardContextRecommenderAndMistZeroLeak() {
        let jsonRec = ToolboxContextRecommender.recommend(clipboardText: #"{"a":1}"#, mistEnabled: false)
        XCTAssertEqual(jsonRec?.toolID, .structuredData)

        let colorRec = ToolboxContextRecommender.recommend(clipboardText: "#67D0B1", mistEnabled: false)
        XCTAssertEqual(colorRec?.toolID, .colorWorkbench)

        let urlRec = ToolboxContextRecommender.recommend(clipboardText: "https://example.com", mistEnabled: false)
        XCTAssertEqual(urlRec?.toolID, .qrBarcode)

        let pdfRec = ToolboxContextRecommender.recommend(
            clipboardText: nil,
            fileURL: URL(fileURLWithPath: "/tmp/sample.pdf"),
            mistEnabled: false
        )
        XCTAssertEqual(pdfRec?.toolID, .pdfToolbox)

        // Privacy redline: Mist Mode MUST suppress all clipboard recommendations.
        let mistRec = ToolboxContextRecommender.recommend(clipboardText: #"{"secret":"value"}"#, mistEnabled: true)
        XCTAssertNil(mistRec)
    }

    func testClipboardContextRecommenderRejectsEmptyHostAndNonWebURLs() {
        XCTAssertNil(ToolboxContextRecommender.recommend(clipboardText: "https://:8080", mistEnabled: false))
        XCTAssertNil(ToolboxContextRecommender.recommend(clipboardText: "https://", mistEnabled: false))
        XCTAssertNil(ToolboxContextRecommender.recommend(clipboardText: "http:///nohost", mistEnabled: false))
        XCTAssertNil(ToolboxContextRecommender.recommend(clipboardText: "file:///etc/hosts", mistEnabled: false))
        XCTAssertNil(ToolboxContextRecommender.recommend(clipboardText: "javascript:alert(1)", mistEnabled: false))

        let valid = ToolboxContextRecommender.recommend(clipboardText: "https://primordialweave.dev/path", mistEnabled: false)
        XCTAssertEqual(valid?.toolID, .qrBarcode)
    }

    @MainActor
    func testToolboxStyleBOverviewAndWorkbenchesRenderLightDarkAndOpaque() async throws {
        _ = NSApplication.shared
        let blobs = try ManagedBlobStore(mode: .memoryOnly)
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobs)
        let engine = TaskEngine()
        let store = ArchiveConvertStore(repository: repo, taskEngine: engine, persistsFavorites: false)
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let zhTable = try TestResourceCatalogLoader.loadLanguageTable("zh-Hans", repoRoot: repoRoot)
        let localize: (String) -> String = { key in zhTable[key] ?? key }

        // Test favorites & suggestion routing
        store.toggleFavorite(.pdfToolbox)
        XCTAssertTrue(store.favoriteTools.contains(.pdfToolbox))

        let bridge = ToolboxHostBridge(
            clipboardSuggestion: {
                ToolboxClipboardSuggestion(toolID: .structuredData, reasonKey: "toolbox.suggest.json", textPayload: #"{"k":1}"#)
            }
        )

        func renderHostingProof<V: View>(_ content: V, scheme: ColorScheme, opaque: Bool, filename: String?) throws -> CGImage {
            let root = ZStack {
                JadeWallpaper()
                content.padding(10)
            }
            .frame(width: 1220, height: 820)
            .environment(\.colorScheme, scheme)
            .environment(\.jadeAccentMaterial, .imperialEmerald)
            .environment(\.jadeForceOpaqueFallback, opaque)

            let hosting = NSHostingView(rootView: root)
            hosting.frame = NSRect(x: 0, y: 0, width: 1220, height: 820)
            hosting.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
            hosting.layoutSubtreeIfNeeded()
            let rep = try XCTUnwrap(hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds))
            hosting.cacheDisplay(in: hosting.bounds, to: rep)
            let cg = try XCTUnwrap(rep.cgImage)
            if let filename,
               let proofDir = ProcessInfo.processInfo.environment["TOOLBOX_PROOF_DIR"],
               !proofDir.isEmpty {
                try saveProofPNG(cg, dir: proofDir, name: filename)
            }
            return cg
        }

        // Render Overview Grid in Light, Dark, and Opaque fallback
        let modes: [(String, ColorScheme, Bool)] = [
            ("overview-light", .light, false),
            ("overview-dark", .dark, false),
            ("overview-opaque", .dark, true)
        ]
        for (label, scheme, opaque) in modes {
            let cg = try renderHostingProof(
                ToolboxHubView(store: store, bridge: bridge, localize: localize),
                scheme: scheme,
                opaque: opaque,
                filename: "toolbox-\(label).png"
            )
            XCTAssertGreaterThanOrEqual(cg.width, 1220)
            XCTAssertGreaterThanOrEqual(cg.height, 820)
        }

        // Render all 12 Focused Workbenches across all 4 workshops
        store.qrPayload = "https://weavepivot.example"
        store.redactInput = "API_KEY=sk-test_1234567890abcdefghijklmnop\nemail=demo@example.com\nip=10.0.1.42"
        for tool in ToolboxToolID.allCases {
            store.openTool(tool)
            let cg = try renderHostingProof(
                ToolboxHubView(store: store, bridge: bridge, localize: localize),
                scheme: .light,
                opaque: false,
                filename: "toolbox-wb-\(tool.rawValue).png"
            )
            XCTAssertGreaterThanOrEqual(cg.width, 1220)
            XCTAssertGreaterThanOrEqual(cg.height, 820)
        }

        store.returnToOverview()
        XCTAssertNil(store.activeTool)
    }

    func testStructuredDataCRLFCSVParsingYAMLQuotingCronRejectionAndBarcodeEmptyHost() throws {
        // 1. RFC 4180 CRLF, CR, LF, quoted CRLF, and escaped double quotes in CSV -> JSON.
        let csv = "a,b\r\n1,2\r\n\"line1\r\nline2\",\"say \"\"hi\"\"\"\r\n3,4\r5,6\n"
        let jsonOut = try ToolboxStructuredDataService.convert(csv, from: .csv, to: .json)
        let rows = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(jsonOut.utf8)) as? [[String: Any]]
        )
        XCTAssertEqual(rows.count, 4)
        XCTAssertEqual(rows[0]["a"] as? String, "1")
        XCTAssertEqual(rows[0]["b"] as? String, "2")
        XCTAssertEqual(rows[1]["a"] as? String, "line1\r\nline2")
        XCTAssertEqual(rows[1]["b"] as? String, "say \"hi\"")
        XCTAssertEqual(rows[2]["a"] as? String, "3")
        XCTAssertEqual(rows[2]["b"] as? String, "4")
        XCTAssertEqual(rows[3]["a"] as? String, "5")
        XCTAssertEqual(rows[3]["b"] as? String, "6")

        // 2. JSON -> YAML quotes strings containing CRLF/CR cleanly.
        let yamlOut = try ToolboxStructuredDataService.convert("{\"msg\":\"a\\r\\nb\"}", from: .json, to: .yaml)
        XCTAssertTrue(yamlOut.contains("msg: \"a\\r\\nb\""), "Unexpected YAML output: \(yamlOut)")

        // 3. Cron expression detector rejects CRLF and CR line breaks.
        XCTAssertFalse(ToolboxTimestampCronService.looksLikeCronExpression("* *\r\n* * *"))
        XCTAssertFalse(ToolboxTimestampCronService.looksLikeCronExpression("* *\r* * *"))
        XCTAssertTrue(ToolboxTimestampCronService.looksLikeCronExpression("*/5 * * * *"))

        // 4. ToolboxDecodedBarcode rejects empty-host URLs.
        XCTAssertEqual(ToolboxDecodedBarcode.classify("https://:8080"), .plainText)
        XCTAssertEqual(ToolboxDecodedBarcode.classify("https://"), .plainText)
        XCTAssertEqual(
            ToolboxDecodedBarcode.classify("https://primordialweave.dev"),
            .webURL(URL(string: "https://primordialweave.dev")!)
        )
    }

    private func saveProofPNG(_ image: CGImage, dir: String, name: String) throws {
        let dirURL = URL(fileURLWithPath: dir, isDirectory: true)
        try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
        let data = try XCTUnwrap(CaptureFlowImageService.encodePNG(image))
        try data.write(to: dirURL.appendingPathComponent(name), options: .atomic)
    }
}
