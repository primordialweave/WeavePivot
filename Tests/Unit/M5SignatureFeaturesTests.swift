import AppKit
import CoreGraphics
import Foundation
import XCTest

private final class StubTextRecognizer: TextRecognizing, @unchecked Sendable {
    let outputText: String
    var callCount = 0

    init(outputText: String) {
        self.outputText = outputText
    }

    func recognizeText(in image: CGImage, languages: [String]) async throws -> String {
        callCount += 1
        return outputText
    }
}

private final class StubPermissionGrantedProvider: ScreenCapturePermissionProviding, @unchecked Sendable {
    func currentPermissionState() -> PermissionState { .granted }
    @MainActor func requestPermission() -> Bool { true }
    @MainActor func openScreenRecordingSettings() {}
}

private final class StubFixedCapturer: ScreenRegionCapturing, @unchecked Sendable {
    func capture(region: CaptureRegion) async throws -> CaptureOutput {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let ctx = CGContext(
            data: nil,
            width: 120,
            height: 80,
            bitsPerComponent: 8,
            bytesPerRow: 120 * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        ctx.setFillColor(CGColor(red: 0.145, green: 0.565, blue: 0.431, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: 120, height: 80))
        let image = ctx.makeImage()!
        let png = try SystemScreenCaptureBroker.encodePNG(from: image)
        return CaptureOutput(region: region, pngData: png, cgImage: image)
    }
}

final class M5SignatureFeaturesTests: XCTestCase {
    private func makeLargePNG(width: Int, height: Int) throws -> Data {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        ctx.setFillColor(CGColor(red: 0.16, green: 0.44, blue: 0.37, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let img = ctx.makeImage()!
        return try SystemScreenCaptureBroker.encodePNG(from: img)
    }

    func testThumbnailServiceDownsamplesBoundsAndEnforcesMemoryOnlyAndLRU() async throws {
        let blobStore = try ManagedBlobStore(mode: .memoryOnly)
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobStore)
        let service = ThumbnailService(mode: .memoryOnly, maxEntries: 8)

        let png = try makeLargePNG(width: 900, height: 600)
        var firstAsset: WeaveAsset?
        for i in 0..<10 {
            let blobID = UUID()
            _ = try await repo.storeManagedBlob(id: blobID, data: png, fileExtension: "png")
            let asset = WeaveAsset(
                kind: .image,
                scopes: [.deskResident],
                payloadLocation: .managedBlob(blobID: blobID, fileExtension: "png"),
                contentFingerprint: "thumb-\(i)",
                byteCount: Int64(png.count)
            )
            _ = try await repo.upsert(asset)
            if i == 0 { firstAsset = asset }

            let thumbData = await service.thumbnailData(for: asset, repository: repo, maxPixelSize: 320)
            let data = try XCTUnwrap(thumbData)
            let rep = try XCTUnwrap(NSImage(data: data)?.representations.first)
            XCTAssertLessThanOrEqual(max(rep.pixelsWide, rep.pixelsHigh), 320)
        }

        // Cache was bounded to `maxEntries == 8`.
        let count = await service.cachedCount()
        XCTAssertEqual(count, 8)
        XCTAssertNotNil(firstAsset)
        await repo.close()
    }

    func testMemoryRepositoryCannotUsePersistentThumbnailCache() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let png = try makeLargePNG(width: 12, height: 12)
        let blobID = UUID()
        let digest = try await repo.storeManagedBlob(id: blobID, data: png, fileExtension: "png")
        let asset = try await repo.upsert(WeaveAsset(
            kind: .image, scopes: [.clipboardHistory],
            payloadLocation: .managedBlob(blobID: blobID, fileExtension: "png"),
            contentFingerprint: digest, byteCount: Int64(png.count)
        ))
        let service = ThumbnailService(mode: .persistent(cacheDirectory: directory))
        let rendered = await service.thumbnailData(for: asset, repository: repo)
        XCTAssertNotNil(rendered)
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path))
    }

    func testAssetContextDetectorHandlesHexColorsJSONAndURLs() {
        let hex3 = AssetContextDetector.detect(in: "#0f8")
        guard case .hexColor(let normalized3, let rgba3) = hex3 else {
            return XCTFail("Expected 3-digit hex color hint")
        }
        XCTAssertEqual(normalized3, "#00FF88")
        XCTAssertTrue(AssetContextDetector.swiftUIColorSnippet(for: rgba3).contains("Color(red:"))

        let jsonHint = AssetContextDetector.detect(in: #"{"b":2,"a":1}"#)
        guard case .prettyJSON(let formatted) = jsonHint else {
            return XCTFail("Expected formatted JSON hint")
        }
        XCTAssertTrue(formatted.contains("\n"))

        XCTAssertNil(AssetContextDetector.detect(in: "{not valid json"))
        XCTAssertNil(AssetContextDetector.detect(in: "plain text note"))

        let urlHint = AssetContextDetector.detect(in: "https://example.com/weavepivot")
        guard case .webURL(let url) = urlHint else {
            return XCTFail("Expected web URL hint")
        }
        XCTAssertEqual(url.host, "example.com")
    }

    @MainActor
    func testJadePinOpacityModelOCRTaskAndReturnFlightRegionForwarding() async throws {
        XCTAssertEqual(JadePinOpacityModel.adjusted(current: 0.3, deltaY: -50), JadePinOpacityModel.minOpacity)
        XCTAssertEqual(JadePinOpacityModel.adjusted(current: 0.9, deltaY: 50), JadePinOpacityModel.maxOpacity)

        let blobStore = try ManagedBlobStore(mode: .memoryOnly)
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobStore)
        let engine = TaskEngine()
        let recognizer = StubTextRecognizer(outputText: "织枢 OCR 提取文本")
        var copiedText: String?
        var forwardedRegion: CaptureRegion?

        let coordinator = CaptureCoordinator(
            repository: repo,
            taskEngine: engine,
            permissionProvider: StubPermissionGrantedProvider(),
            capturer: StubFixedCapturer(),
            textRecognizer: recognizer,
            pasteboardWriter: { _, _ in },
            textPasteboardWriter: { copiedText = $0 },
            presentsOverlays: false
        )
        coordinator.onAssetCollected = { _, region in
            forwardedRegion = region
        }

        let display = CaptureDisplayGeometry(
            displayID: 7,
            framePoints: CGRect(x: 0, y: 0, width: 1440, height: 900),
            backingScaleFactor: 2.0
        )
        await coordinator.completeSelection(
            globalRect: CGRect(x: 100, y: 200, width: 120, height: 80),
            displays: [display]
        )

        // Pin & OCR from last capture.
        coordinator.pinLastCaptureToScreen()
        XCTAssertEqual(coordinator.activePinnedWindowCount, 1)

        let maybeOCRTaskID = await coordinator.extractTextFromLastCapture()
        let ocrTaskID = try XCTUnwrap(maybeOCRTaskID)
        await engine.awaitCompletion(id: ocrTaskID)
        let ocrRecord = await engine.record(id: ocrTaskID)
        XCTAssertEqual(ocrRecord?.state, .succeeded)
        XCTAssertEqual(recognizer.callCount, 1)
        XCTAssertEqual(copiedText, "织枢 OCR 提取文本")

        // Collect to Desk forwards exact CaptureRegion for SIG-02 Return Flight.
        _ = await coordinator.collectLastCaptureToDesk()
        XCTAssertEqual(forwardedRegion?.displayID, 7)
        XCTAssertEqual(forwardedRegion?.globalPointsRect, CGRect(x: 100, y: 200, width: 120, height: 80))

        // Plugin deactivation cleans up all pinned windows.
        let plugin = CapturePlugin(coordinator: coordinator)
        await plugin.deactivate()
        XCTAssertEqual(coordinator.activePinnedWindowCount, 0)
        await repo.close()
    }
}
