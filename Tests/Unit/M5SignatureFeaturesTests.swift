import AppKit
import AVFoundation
import CoreGraphics
import CoreVideo
import Foundation
import QuickLookUI
import XCTest
@testable import WeavePluginKit
@testable import WeaveKernelCore
@testable import WeaveServices
@testable import WeaveFlowEngine
@testable import WeaveDesignSystem
@testable import WeaveMediaUI
@testable import WeaveCapturePlugin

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

    @MainActor
    func testSpacebarQuickLookPolicyRespectsWindowTextInputsOverlaysAndShellWindowControl() throws {
        let hostWindow = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 220),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        hostWindow.isReleasedWhenClosed = false
        let otherWindow = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 200, height: 140),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        otherWindow.isReleasedWhenClosed = false
        defer {
            hostWindow.close()
            otherWindow.close()
        }

        func makeKeyEvent(
            keyCode: UInt16,
            window: NSWindow,
            modifiers: NSEvent.ModifierFlags = [],
            isARepeat: Bool = false
        ) throws -> NSEvent {
            try XCTUnwrap(NSEvent.keyEvent(
                with: .keyDown,
                location: .zero,
                modifierFlags: modifiers,
                timestamp: 0,
                windowNumber: window.windowNumber,
                context: nil,
                characters: keyCode == 49 ? " " : "a",
                charactersIgnoringModifiers: keyCode == 49 ? " " : "a",
                isARepeat: isARepeat,
                keyCode: keyCode
            ))
        }

        // Plain Space on hostWindow with no firstResponder (e.g. initial tab load or after search blur) triggers QuickLook.
        hostWindow.makeFirstResponder(nil)
        let plainSpace = try makeKeyEvent(keyCode: 49, window: hostWindow)
        XCTAssertTrue(JadeSpacebarKeyPolicy.shouldHandleSpacebar(
            event: plainSpace,
            in: hostWindow,
            isEnabled: true,
            isOverlayActive: false
        ))

        // Disabled, overlay active, modifiers, repeat, wrong key, or wrong window must all be ignored.
        XCTAssertFalse(JadeSpacebarKeyPolicy.shouldHandleSpacebar(
            event: plainSpace, in: hostWindow, isEnabled: false, isOverlayActive: false
        ))
        XCTAssertFalse(JadeSpacebarKeyPolicy.shouldHandleSpacebar(
            event: plainSpace, in: hostWindow, isEnabled: true, isOverlayActive: true
        ))
        let cmdSpace = try makeKeyEvent(keyCode: 49, window: hostWindow, modifiers: [.command])
        XCTAssertFalse(JadeSpacebarKeyPolicy.shouldHandleSpacebar(
            event: cmdSpace, in: hostWindow, isEnabled: true, isOverlayActive: false
        ))
        let repeatSpace = try makeKeyEvent(keyCode: 49, window: hostWindow, isARepeat: true)
        XCTAssertFalse(JadeSpacebarKeyPolicy.shouldHandleSpacebar(
            event: repeatSpace, in: hostWindow, isEnabled: true, isOverlayActive: false
        ))
        let returnKey = try makeKeyEvent(keyCode: 36, window: hostWindow)
        XCTAssertFalse(JadeSpacebarKeyPolicy.shouldHandleSpacebar(
            event: returnKey, in: hostWindow, isEnabled: true, isOverlayActive: false
        ))
        let otherWindowSpace = try makeKeyEvent(keyCode: 49, window: otherWindow)
        XCTAssertFalse(JadeSpacebarKeyPolicy.shouldHandleSpacebar(
            event: otherWindowSpace, in: hostWindow, isEnabled: true, isOverlayActive: false
        ))

        // Active text editor must never have Spacebar stolen.
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 120, height: 40))
        hostWindow.contentView?.addSubview(textView)
        hostWindow.makeFirstResponder(textView)
        XCTAssertFalse(JadeSpacebarKeyPolicy.shouldHandleSpacebar(
            event: plainSpace, in: hostWindow, isEnabled: true, isOverlayActive: false
        ))

        // ClipboardQuickLookController attaches/detaches QLPreviewPanel control cleanly and handles Space/Esc dismiss.
        let qlController = ClipboardQuickLookController(
            stagingDirectory: FileManager.default.temporaryDirectory
                .appendingPathComponent("weavepivot-ql-test-\(UUID().uuidString)", isDirectory: true)
        )
        defer { qlController.cleanUpStagedFiles() }
        if let panel = QLPreviewPanel.shared() {
            qlController.beginControl(for: panel)
            XCTAssertTrue(panel.dataSource === qlController)
            XCTAssertTrue(panel.delegate === qlController)
            XCTAssertTrue(qlController.previewPanel(panel, handle: plainSpace))
            XCTAssertFalse(qlController.previewPanel(panel, handle: returnKey))
            qlController.endControl(for: panel)
            XCTAssertNil(panel.dataSource)
            XCTAssertNil(panel.delegate)
        }
    }

    func testThumbnailServiceGeneratesFilePDFVideoAndImageThumbnailsAndPreservesOnReconcile() async throws {
        let rootDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("weavepivot-thumb-files-\(UUID().uuidString)", isDirectory: true)
        let cacheDir = rootDir.appendingPathComponent("Cache", isDirectory: true)
        let folderURL = rootDir.appendingPathComponent("SampleFolder", isDirectory: true)
        try FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: rootDir) }

        let pdfURL = rootDir.appendingPathComponent("brief.pdf")
        let pdfData = try makeSyntheticPDFData()
        try pdfData.write(to: pdfURL)

        let videoURL = rootDir.appendingPathComponent("clip.mp4")
        try await writeSyntheticMP4Video(to: videoURL, width: 160, height: 120)

        let externalPhotoURL = rootDir.appendingPathComponent("copied-photo.png")
        try makeLargePNG(width: 480, height: 320).write(to: externalPhotoURL)

        let zipURL = rootDir.appendingPathComponent("archive.zip")
        try Data("PK\u{05}\u{06}".utf8).write(to: zipURL)

        let repo = try SQLiteAssetRepository(
            mode: .persistent(databaseURL: rootDir.appendingPathComponent("test.sqlite")),
            blobStore: ManagedBlobStore(mode: .persistent(rootURL: rootDir.appendingPathComponent("Blobs", isDirectory: true)))
        )
        let service = ThumbnailService(mode: .persistent(cacheDirectory: cacheDir), maxEntries: 16)

        let pdfAsset = try await repo.upsert(WeaveAsset(
            kind: .file,
            scopes: [.deskResident],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: pdfURL.path),
            contentFingerprint: "pdf-1",
            byteCount: Int64(pdfData.count)
        ))
        let videoAsset = try await repo.upsert(WeaveAsset(
            kind: .file,
            scopes: [.deskResident, .clipboardHistory],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: videoURL.path),
            contentFingerprint: "mp4-1",
            byteCount: 1024
        ))
        let finderCopiedPhoto = try await repo.upsert(WeaveAsset(
            kind: .file,
            scopes: [.clipboardHistory],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: externalPhotoURL.path),
            contentFingerprint: "file-png-1",
            byteCount: 2048
        ))
        let zipAsset = try await repo.upsert(WeaveAsset(
            kind: .file,
            scopes: [.deskResident],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: zipURL.path),
            contentFingerprint: "zip-1",
            byteCount: 4
        ))
        let folderAsset = try await repo.upsert(WeaveAsset(
            kind: .file,
            scopes: [.deskResident],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: folderURL.path),
            contentFingerprint: "dir-1",
            byteCount: 0
        ))

        XCTAssertTrue(ThumbnailService.supportsThumbnail(for: pdfAsset))
        XCTAssertTrue(ThumbnailService.supportsThumbnail(for: videoAsset))
        XCTAssertTrue(ThumbnailService.supportsThumbnail(for: finderCopiedPhoto))
        XCTAssertFalse(ThumbnailService.supportsThumbnail(for: zipAsset))

        for asset in [pdfAsset, videoAsset, finderCopiedPhoto] {
            let thumbData = await service.thumbnailData(for: asset, repository: repo, maxPixelSize: 320)
            let bytes = try XCTUnwrap(thumbData, "Expected thumbnail for \(asset.defaultDisplayTitle)")
            let rep = try XCTUnwrap(NSImage(data: bytes)?.representations.first)
            XCTAssertGreaterThan(rep.pixelsWide, 0)
            XCTAssertLessThanOrEqual(max(rep.pixelsWide, rep.pixelsHigh), 320)
        }

        // Archives and directories must keep bespoke Jade glyphs (nil thumbnail).
        let zipThumb = await service.thumbnailData(for: zipAsset, repository: repo, maxPixelSize: 320)
        XCTAssertNil(zipThumb)
        let folderThumb = await service.thumbnailData(for: folderAsset, repository: repo, maxPixelSize: 320)
        XCTAssertNil(folderThumb)

        // Reconcile must retain cached thumbnails for active `.file` assets while purging orphans.
        let orphanFile = cacheDir.appendingPathComponent("orphan-stale.png")
        try Data([0x89, 0x50, 0x4E, 0x47]).write(to: orphanFile)
        let removed = await service.reconcileOrphanedThumbnails(keeping: [pdfAsset, videoAsset, finderCopiedPhoto])
        XCTAssertEqual(removed, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: orphanFile.path))
        let cachedAfterReconcile = await service.cachedCount()
        XCTAssertEqual(cachedAfterReconcile, 3)

        // Memory-only managed PDF blob renders in memory without touching disk cache.
        let memRepo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let memCacheDir = rootDir.appendingPathComponent("ShouldNotExist", isDirectory: true)
        let memService = ThumbnailService(mode: .persistent(cacheDirectory: memCacheDir))
        let pdfBlobID = UUID()
        let pdfDigest = try await memRepo.storeManagedBlob(id: pdfBlobID, data: pdfData, fileExtension: "pdf")
        let memPDFAsset = try await memRepo.upsert(WeaveAsset(
            kind: .file,
            scopes: [.clipboardHistory],
            payloadLocation: .managedBlob(blobID: pdfBlobID, fileExtension: "pdf"),
            contentFingerprint: pdfDigest,
            byteCount: Int64(pdfData.count)
        ))
        let memPDFThumb = await memService.thumbnailData(for: memPDFAsset, repository: memRepo, maxPixelSize: 320)
        XCTAssertNotNil(memPDFThumb)
        XCTAssertFalse(FileManager.default.fileExists(atPath: memCacheDir.path))

        await memRepo.close()
        await repo.close()
    }

    private func makeSyntheticPDFData() throws -> Data {
        let mutable = NSMutableData()
        var mediaBox = CGRect(x: 0, y: 0, width: 200, height: 260)
        guard let consumer = CGDataConsumer(data: mutable as CFMutableData),
              let ctx = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else {
            throw NSError(domain: "M5Tests", code: 2)
        }
        ctx.beginPDFPage(nil)
        ctx.setFillColor(CGColor(red: 0.12, green: 0.56, blue: 0.44, alpha: 1))
        ctx.fill(CGRect(x: 20, y: 180, width: 160, height: 48))
        ctx.endPDFPage()
        ctx.closePDF()
        return mutable as Data
    }

    func testManagedBlobVideoNonZeroPTSAndMemoryOnlyThumbnailPrivacy() async throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("weavepivot-video-thumb-\(UUID().uuidString)", isDirectory: true)
        let cacheDir = dir.appendingPathComponent("Cache", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let offsetVideoURL = dir.appendingPathComponent("screen-recording-offset.mp4")
        let nonZeroStart = CMTime(seconds: 2.5, preferredTimescale: 600)
        try await writeSyntheticMP4Video(to: offsetVideoURL, width: 160, height: 96, startTime: nonZeroStart)
        let videoBytes = try Data(contentsOf: offsetVideoURL)

        // 1. Persistent managed-blob video (Capture quick recording / Desk copy-on-import) + external non-zero PTS video
        let persistentRepo = try SQLiteAssetRepository(
            mode: .persistent(databaseURL: dir.appendingPathComponent("store.sqlite")),
            blobStore: ManagedBlobStore(mode: .persistent(rootURL: dir.appendingPathComponent("Blobs", isDirectory: true)))
        )
        let persistentService = ThumbnailService(mode: .persistent(cacheDirectory: cacheDir), maxEntries: 16)

        let managedBlobID = UUID()
        let managedDigest = try await persistentRepo.storeManagedBlob(id: managedBlobID, data: videoBytes, fileExtension: "mp4")
        let resolvedBlobURL = await persistentRepo.managedBlobURL(id: managedBlobID, fileExtension: "mp4")
        XCTAssertNotNil(resolvedBlobURL, "Persistent managed video blob should expose its POSIX-verified on-disk URL")

        let managedVideoAsset = try await persistentRepo.upsert(WeaveAsset(
            kind: .file,
            scopes: [.deskResident],
            payloadLocation: .managedBlob(blobID: managedBlobID, fileExtension: "mp4"),
            contentFingerprint: managedDigest,
            byteCount: Int64(videoBytes.count)
        ))

        let managedThumbData = await persistentService.thumbnailData(for: managedVideoAsset, repository: persistentRepo, maxPixelSize: 240)
        let managedBytes = try XCTUnwrap(managedThumbData, "Persistent managed-blob .mp4 video must render a native preview frame")
        let managedRep = try XCTUnwrap(NSImage(data: managedBytes)?.representations.first)
        XCTAssertGreaterThan(managedRep.pixelsWide, 0)
        XCTAssertGreaterThan(managedRep.pixelsHigh, 0)

        let externalOffsetAsset = try await persistentRepo.upsert(WeaveAsset(
            kind: .file,
            scopes: [.deskResident],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: offsetVideoURL.path),
            contentFingerprint: "offset-mp4-1",
            byteCount: Int64(videoBytes.count)
        ))
        let externalOffsetData = await persistentService.thumbnailData(for: externalOffsetAsset, repository: persistentRepo, maxPixelSize: 240)
        let externalBytes = try XCTUnwrap(externalOffsetData, "External video with non-zero track start PTS must render a native preview frame")
        let externalRep = try XCTUnwrap(NSImage(data: externalBytes)?.representations.first)
        XCTAssertGreaterThan(externalRep.pixelsWide, 0)
        XCTAssertGreaterThan(externalRep.pixelsHigh, 0)

        // 2. Memory-only mode must never write/stage managed video blobs to disk
        let memoryRepo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let memoryCacheDir = dir.appendingPathComponent("ShouldNotExistMemory", isDirectory: true)
        let memoryService = ThumbnailService(mode: .persistent(cacheDirectory: memoryCacheDir), maxEntries: 16)
        let memoryBlobID = UUID()
        let memoryDigest = try await memoryRepo.storeManagedBlob(id: memoryBlobID, data: videoBytes, fileExtension: "mp4")
        let memoryBlobURL = await memoryRepo.managedBlobURL(id: memoryBlobID, fileExtension: "mp4")
        XCTAssertNil(memoryBlobURL, "Memory-only managed blobs must never expose or stage an on-disk URL")

        let memoryVideoAsset = try await memoryRepo.upsert(WeaveAsset(
            kind: .file,
            scopes: [.deskResident],
            payloadLocation: .managedBlob(blobID: memoryBlobID, fileExtension: "mp4"),
            contentFingerprint: memoryDigest,
            byteCount: Int64(videoBytes.count)
        ))
        let memoryThumbData = await memoryService.thumbnailData(for: memoryVideoAsset, repository: memoryRepo, maxPixelSize: 240)
        XCTAssertNil(memoryThumbData, "Memory-only managed video blobs should skip disk staging cleanly")
        XCTAssertFalse(FileManager.default.fileExists(atPath: memoryCacheDir.path),
                       "Memory-only thumbnail path must not create disk cache directory")

        await memoryRepo.close()
        await persistentRepo.close()
    }

    @MainActor
    func testWeaveWeftPreviewPrewarmReactivityAndQuickLookControl() async {
        let host = WeaveWeftHost(localize: { $0 })
        var requestedIDs: [UUID] = []
        var quickLookedIDs: [UUID] = []

        host.requestThumbnail = { asset in
            requestedIDs.append(asset.id)
        }
        host.onQuickLook = { asset in
            quickLookedIDs.append(asset.id)
        }

        let videoAsset = WeaveAsset(
            kind: .file,
            scopes: [.deskResident],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/tmp/demo.mp4"),
            contentFingerprint: "weft-video-1",
            byteCount: 2048
        )
        let pdfAsset = WeaveAsset(
            kind: .file,
            scopes: [.clipboardHistory],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/tmp/spec.pdf"),
            contentFingerprint: "weft-pdf-1",
            byteCount: 1024
        )
        let zipAsset = WeaveAsset(
            kind: .file,
            scopes: [.clipboardHistory],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/tmp/archive.zip"),
            contentFingerprint: "weft-zip-1",
            byteCount: 512
        )
        let textAsset = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("Hello"),
            contentFingerprint: "weft-text-1",
            byteCount: 5
        )

        host.updateAssets([videoAsset, pdfAsset, zipAsset, textAsset])
        XCTAssertEqual(Set(requestedIDs), Set([videoAsset.id, pdfAsset.id]),
                       "Golden Weft should prewarm thumbnails for videos and PDFs while skipping archives and plain text")

        let initialRevision = host.thumbnailRevision
        host.notifyThumbnailLoaded(UUID())
        XCTAssertEqual(host.thumbnailRevision, initialRevision,
                       "Unrelated asset thumbnail completion must not bump thumbnailRevision")

        host.notifyThumbnailLoaded(videoAsset.id)
        XCTAssertEqual(host.thumbnailRevision, initialRevision + 1,
                       "Hosted asset thumbnail completion must bump thumbnailRevision so cards & zoom preview re-render")

        host.requestQuickLook(for: videoAsset)
        await Task.yield()
        await Task.yield()
        XCTAssertEqual(quickLookedIDs, [videoAsset.id],
                       "Golden Weft requestQuickLook must dispatch to onQuickLook")

        let panel = WeaveWeftPanel(contentView: NSView())
        XCTAssertFalse(panel.acceptsPreviewPanelControl(nil),
                       "Hidden non-key WeaveWeftPanel must not hijack QLPreviewPanel from ShellWindow")
        panel.holdsKey = true
        XCTAssertTrue(panel.acceptsPreviewPanelControl(nil),
                      "Active WeaveWeftPanel holding key must participate in QLPreviewPanelController responder chain")
    }

    private func writeSyntheticMP4Video(
        to url: URL,
        width: Int,
        height: Int,
        startTime: CMTime = .zero
    ) async throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height
        ]
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        input.expectsMediaDataInRealTime = false
        let attrs: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height
        ]
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: attrs)
        writer.add(input)
        XCTAssertTrue(writer.startWriting())
        writer.startSession(atSourceTime: startTime)

        var pixelBuffer: CVPixelBuffer?
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault,
            width,
            height,
            kCVPixelFormatType_32BGRA,
            attrs as CFDictionary,
            &pixelBuffer
        )
        XCTAssertEqual(status, kCVReturnSuccess)
        let buffer = try XCTUnwrap(pixelBuffer)
        CVPixelBufferLockBaseAddress(buffer, [])
        if let base = CVPixelBufferGetBaseAddress(buffer) {
            memset(base, 0x7A, CVPixelBufferGetBytesPerRow(buffer) * height)
        }
        CVPixelBufferUnlockBaseAddress(buffer, [])

        while !input.isReadyForMoreMediaData {
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        XCTAssertTrue(adaptor.append(buffer, withPresentationTime: startTime))
        while !input.isReadyForMoreMediaData {
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        let secondFrameTime = CMTimeAdd(startTime, CMTime(value: 1, timescale: 2))
        XCTAssertTrue(adaptor.append(buffer, withPresentationTime: secondFrameTime))
        input.markAsFinished()
        await writer.finishWriting()
        XCTAssertEqual(writer.status, .completed)
    }
}
