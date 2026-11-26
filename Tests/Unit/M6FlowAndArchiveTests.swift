import AppKit
import CoreGraphics
import Foundation
import XCTest

private final class StubFlowTextRecognizer: TextRecognizing, @unchecked Sendable {
    let rawOutput: String

    init(rawOutput: String) {
        self.rawOutput = rawOutput
    }

    func recognizeText(in image: CGImage, languages: [String]) async throws -> String {
        rawOutput
    }
}

final class M6FlowAndArchiveTests: XCTestCase {
    private func makeTempDirectory() throws -> URL {
        let base = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("weavepivot-m6-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(
            at: base,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        return base
    }

    private func makeTestImageData(width: Int = 160, height: Int = 120) throws -> Data {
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
        ctx.setFillColor(CGColor(red: 0.404, green: 0.816, blue: 0.694, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = ctx.makeImage()!
        return try SystemScreenCaptureBroker.encodePNG(from: image)
    }

    private func craftSingleEntryZip(
        entryPath: String,
        payload: Data,
        externalAttributes: UInt32 = UInt32(0o100644) << 16,
        overrideUncompressedSize: UInt32? = nil
    ) throws -> Data {
        let zipper = SafeZipArchiveService()
        let data = try zipper.createArchive(entries: [ArchiveInputEntry(relativePath: "placeholder.txt", data: payload)])
        // Locate Central Directory & rewrite name / attrs on single entry cleanly
        let eocdOffset = data.count - 22
        let cdOffset = Int(UInt32(data[eocdOffset + 16]) | (UInt32(data[eocdOffset + 17]) << 8) | (UInt32(data[eocdOffset + 18]) << 16) | (UInt32(data[eocdOffset + 19]) << 24))
        // Rebuild cleanly with exact custom attributes/path
        let localCompSize = UInt32(data[18]) | (UInt32(data[19]) << 8) | (UInt32(data[20]) << 16) | (UInt32(data[21]) << 24)
        let crc = UInt32(data[14]) | (UInt32(data[15]) << 8) | (UInt32(data[16]) << 16) | (UInt32(data[17]) << 24)
        let method = UInt16(data[8]) | (UInt16(data[9]) << 8)
        let localNameLen = Int(UInt16(data[26]) | (UInt16(data[27]) << 8))
        let compressedPayload = data.subdata(in: (30 + localNameLen)..<(30 + localNameLen + Int(localCompSize)))
        _ = cdOffset

        let nameData = Data(entryPath.utf8)
        let uncompSize = overrideUncompressedSize ?? UInt32(payload.count)

        func u16(_ v: UInt16) -> [UInt8] { [UInt8(v & 0xFF), UInt8((v >> 8) & 0xFF)] }
        func u32(_ v: UInt32) -> [UInt8] { [UInt8(v & 0xFF), UInt8((v >> 8) & 0xFF), UInt8((v >> 16) & 0xFF), UInt8((v >> 24) & 0xFF)] }

        var out = Data()
        out.append(contentsOf: u32(0x0403_4B50))
        out.append(contentsOf: u16(20))
        out.append(contentsOf: u16(0x0800))
        out.append(contentsOf: u16(method))
        out.append(contentsOf: u16(0))
        out.append(contentsOf: u16(0x5421))
        out.append(contentsOf: u32(crc))
        out.append(contentsOf: u32(localCompSize))
        out.append(contentsOf: u32(uncompSize))
        out.append(contentsOf: u16(UInt16(nameData.count)))
        out.append(contentsOf: u16(0))
        out.append(nameData)
        out.append(compressedPayload)

        let newCDOffset = UInt32(out.count)
        var cd = Data()
        cd.append(contentsOf: u32(0x0201_4B50))
        cd.append(contentsOf: u16(0x031E))
        cd.append(contentsOf: u16(20))
        cd.append(contentsOf: u16(0x0800))
        cd.append(contentsOf: u16(method))
        cd.append(contentsOf: u16(0))
        cd.append(contentsOf: u16(0x5421))
        cd.append(contentsOf: u32(crc))
        cd.append(contentsOf: u32(localCompSize))
        cd.append(contentsOf: u32(uncompSize))
        cd.append(contentsOf: u16(UInt16(nameData.count)))
        cd.append(contentsOf: u16(0))
        cd.append(contentsOf: u16(0))
        cd.append(contentsOf: u16(0))
        cd.append(contentsOf: u16(0))
        cd.append(contentsOf: u32(externalAttributes))
        cd.append(contentsOf: u32(0))
        cd.append(nameData)

        out.append(cd)
        out.append(contentsOf: u32(0x0605_4B50))
        out.append(contentsOf: u16(0))
        out.append(contentsOf: u16(0))
        out.append(contentsOf: u16(1))
        out.append(contentsOf: u16(1))
        out.append(contentsOf: u32(UInt32(cd.count)))
        out.append(contentsOf: u32(newCDOffset))
        out.append(contentsOf: u16(0))
        return out
    }

    func testSafeZipRoundTripAndRejectsTraversalSymlinkAndZipBomb() throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let service = SafeZipArchiveService()
        let zipData = try service.createArchive(entries: [
            ArchiveInputEntry(relativePath: "docs/readme.txt", data: Data("Liquid Celadon Glass".utf8)),
            ArchiveInputEntry(relativePath: "docs/readme.txt", data: Data("Duplicate Name".utf8)),
            ArchiveInputEntry(relativePath: "assets/data.bin", data: Data(repeating: 0x2A, count: 2048))
        ])

        let zipURL = tempDir.appendingPathComponent("safe-bundle.zip")
        try zipData.write(to: zipURL)

        let report = try service.inspect(fileURL: zipURL)
        XCTAssertTrue(report.isSafe)
        XCTAssertEqual(report.entries.count, 3)

        let extractedDir = tempDir.appendingPathComponent("Out", isDirectory: true)
        try FileManager.default.createDirectory(at: extractedDir, withIntermediateDirectories: true)
        let extractedFiles = try service.extractSafeArchive(fileURL: zipURL, destinationRoot: extractedDir)
        XCTAssertEqual(extractedFiles.count, 3)
        XCTAssertEqual(
            try String(contentsOf: extractedDir.appendingPathComponent("safe-bundle/docs/readme.txt"), encoding: .utf8),
            "Liquid Celadon Glass"
        )
        XCTAssertEqual(
            try String(contentsOf: extractedDir.appendingPathComponent("safe-bundle/docs/readme-2.txt"), encoding: .utf8),
            "Duplicate Name"
        )

        // Path traversal rejected
        let traversalData = try craftSingleEntryZip(entryPath: "../escape.txt", payload: Data("bad".utf8))
        let traversalReport = service.inspect(data: traversalData, archiveName: "traversal.zip")
        XCTAssertFalse(traversalReport.isSafe)
        XCTAssertTrue(traversalReport.violations.contains(.pathTraversal(entryName: "../escape.txt")))

        // Symlink rejected
        let symlinkData = try craftSingleEntryZip(
            entryPath: "link.txt",
            payload: Data("/etc/passwd".utf8),
            externalAttributes: UInt32(0o120777) << 16
        )
        let symlinkReport = service.inspect(data: symlinkData, archiveName: "symlink.zip")
        XCTAssertFalse(symlinkReport.isSafe)
        XCTAssertTrue(symlinkReport.violations.contains(.symbolicLink(entryName: "link.txt")))

        // Compression ratio zip bomb caught by custom policy
        let zeroRun = Data(repeating: 0, count: 32_768)
        let zipBombData = try service.createArchive(entries: [ArchiveInputEntry(relativePath: "zeros.bin", data: zeroRun)])
        let strictPolicy = ZipSecurityPolicy(maxCompressionRatio: 20.0, minBytesForRatioCheck: 4_096)
        let bombReport = service.inspect(data: zipBombData, archiveName: "bomb.zip", policy: strictPolicy)
        XCTAssertFalse(bombReport.isSafe)

        // Spoofed small header uncompressed size vs larger actual DEFLATE stream aborts on inflate
        let spoofedData = try craftSingleEntryZip(
            entryPath: "spoof.bin",
            payload: Data(repeating: 0x41, count: 8192),
            overrideUncompressedSize: 32
        )
        let spoofReport = service.inspect(data: spoofedData, archiveName: "spoof.zip")
        XCTAssertThrowsError(try service.extractEntryData(from: spoofedData, entry: spoofReport.entries[0]))
    }

    func testImageConversionServiceFormatsDownscalingAndSourceSafety() throws {
        let converter = ImageConversionService()
        let srcPNG = try makeTestImageData(width: 160, height: 120)

        for format in [ImageOutputFormat.jpeg, .heic, .tiff] {
            let converted = try converter.convert(
                imageData: srcPNG,
                sourceName: "sample.png",
                options: ImageConversionOptions(format: format, compressionQuality: 0.8, maxPixelDimension: 80, stripMetadata: true)
            )
            XCTAssertEqual(converted.pixelWidth, 80)
            XCTAssertEqual(converted.pixelHeight, 60)
            XCTAssertEqual(converted.suggestedFilename, "sample.\(format.fileExtension)")
            XCTAssertFalse(converted.data.isEmpty)
        }
    }

    @MainActor
    func testOCRTextCleanerAndFlowPresetsEndToEnd() async throws {
        let rawOCR = "以织为枢，将分散的\n剪贴板与截图\n连接起来。\n\nInter-\nactive Flow\n- item one\n- item two"
        let cleaned = OCRTextCleaner.clean(rawOCR)
        XCTAssertTrue(cleaned.contains("以织为枢，将分散的剪贴板与截图连接起来。"))
        XCTAssertTrue(cleaned.contains("Interactive Flow"))
        XCTAssertTrue(cleaned.contains("- item one"))

        let blobStore = try ManagedBlobStore(mode: .memoryOnly)
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobStore)
        let engine = TaskEngine()
        var copiedTexts: [String] = []

        let runner = FlowPresetRunner(
            repository: repo,
            taskEngine: engine,
            ocrService: StubFlowTextRecognizer(rawOutput: "Liquid Celadon\nGlass"),
            onWritePasteboardText: { text in copiedTexts.append(text) }
        )

        let pngData = try makeTestImageData(width: 120, height: 90)
        let imgBlobID = UUID()
        _ = try await repo.storeManagedBlob(id: imgBlobID, data: pngData, fileExtension: "png")
        let imgAsset = try await repo.upsert(
            WeaveAsset(
                kind: .image,
                scopes: [.deskResident],
                payloadLocation: .managedBlob(blobID: imgBlobID, fileExtension: "png"),
                contentFingerprint: "m6-img-1",
                byteCount: Int64(pngData.count)
            ),
            title: "m6-test.png",
            searchText: "m6-test"
        )

        // Preset 1: OCR + Clean + Pasteboard + Desk
        let ocrAsset = await runner.runCaptureOCRPreset()
        XCTAssertEqual(copiedTexts, ["Liquid Celadon Glass"])
        XCTAssertEqual(runner.lastCleanedOCRText, "Liquid Celadon Glass")
        XCTAssertNotNil(ocrAsset)

        // Preset 2: Batch Image Convert
        runner.imageTargetFormat = .jpeg
        runner.imageMaxDimension = 60
        let convertedAssets = await runner.runBatchImageConvertPreset(explicitAssetIDs: [imgAsset.id])
        XCTAssertEqual(convertedAssets.count, 1)

        // Preset 3: Bundle Archive ZIP and inspect via SafeZipArchiveService
        let zipAsset = await runner.runBundleZipPreset(explicitAssetIDs: [imgAsset.id, ocrAsset!.id])
        guard let zipBlobID = zipAsset?.payloadLocation.ownedBlobID else {
            return XCTFail("Expected owned zip blob on Desk")
        }
        let zipBytes = try await repo.readManagedBlob(id: zipBlobID, fileExtension: "zip")
        let zipReport = SafeZipArchiveService().inspect(data: zipBytes, archiveName: "bundle.zip")
        XCTAssertTrue(zipReport.isSafe)
        XCTAssertEqual(zipReport.entries.count, 2)
    }

    @MainActor
    func testWorkspaceProfilesTogglePluginsAndMistShield() async throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let blobStore = try ManagedBlobStore(mode: .memoryOnly)
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobStore)
        let engine = TaskEngine()
        let board = NSPasteboard(name: NSPasteboard.Name("com.willxue.pw.weavepivot.m6.\(UUID().uuidString)"))
        let clipboardStore = ClipboardStore(repository: repo, broker: PasteboardBroker(board: board))
        let deskStore = DeskStore(repository: repo, taskEngine: engine)
        let flowRunner = FlowPresetRunner(repository: repo, taskEngine: engine)
        let orchestrator = WorkflowOrchestrator(
            repository: repo,
            store: WorkflowPersistenceStore(mode: .ephemeral),
            taskEngine: engine
        )
        let archiveStore = ArchiveConvertStore(repository: repo, taskEngine: engine)

        let deskPlugin = DeskPlugin(store: deskStore)
        let clipboardPlugin = ClipboardPlugin(store: clipboardStore, liveMonitoring: true)
        let flowPlugin = FlowPlugin(runner: flowRunner, orchestrator: orchestrator)
        let archivePlugin = ArchiveConvertPlugin(store: archiveStore)

        let registry = PluginRegistry()
        for plugin in [deskPlugin as any WeavePlugin, clipboardPlugin, flowPlugin, archivePlugin] {
            try await registry.register(plugin)
        }
        _ = await registry.activateAllEnabled()
        let initialSnapshots = await registry.snapshots()
        XCTAssertEqual(initialSnapshots.filter(\.state.isActive).count, 4)
        XCTAssertTrue(clipboardStore.broker.isRunning)

        let profile = WorkspaceProfile.focusPresentation
        for id in [ClipboardPlugin.pluginID, FlowPlugin.pluginID, ArchiveConvertPlugin.pluginID] {
            try await registry.setEnabled(!profile.disabledPluginIDs.contains(id), id: id)
        }
        clipboardStore.setMistEnabled(profile.enablesMistShield)

        XCTAssertTrue(clipboardStore.mistEnabled)
        XCTAssertFalse(clipboardStore.broker.isRunning)
        XCTAssertFalse(flowPlugin.isActivated)
        XCTAssertFalse(archivePlugin.isActivated)
        let deskSnap = await registry.snapshot(id: DeskPlugin.pluginID)
        XCTAssertEqual(deskSnap?.state, .active)

        let settingsURL = tempDir.appendingPathComponent("Preferences/settings.json")
        let settingsStore = SettingsStore(mode: .persistent(fileURL: settingsURL))
        _ = try settingsStore.update { prefs in
            prefs.activeProfile = profile
            prefs.disabledPluginIDs = profile.disabledPluginIDs
        }
        let reloaded = SettingsStore(mode: .persistent(fileURL: settingsURL))
        XCTAssertEqual(reloaded.current.activeProfile, .focusPresentation)
        XCTAssertEqual(reloaded.current.disabledPluginIDs, profile.disabledPluginIDs)

        let restoredProfile = WorkspaceProfile.allRound
        for id in [ClipboardPlugin.pluginID, FlowPlugin.pluginID, ArchiveConvertPlugin.pluginID] {
            try await registry.setEnabled(!restoredProfile.disabledPluginIDs.contains(id), id: id)
        }
        clipboardStore.setMistEnabled(restoredProfile.enablesMistShield)
        XCTAssertFalse(clipboardStore.mistEnabled)
        XCTAssertTrue(clipboardStore.broker.isRunning)
        XCTAssertTrue(flowPlugin.isActivated)
        XCTAssertTrue(archivePlugin.isActivated)

        await registry.deactivateAll()
    }
}
