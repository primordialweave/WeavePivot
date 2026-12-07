import AppKit
import CoreGraphics
import Foundation
import UniformTypeIdentifiers
import XCTest
@testable import WeavePluginKit
@testable import WeaveKernelCore
@testable import WeaveServices
@testable import WeaveFlowEngine
@testable import WeaveArchiveConvertPlugin
@testable import WeaveClipboardPlugin
@testable import WeaveDeskPlugin
@testable import WeaveFlowPlugin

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

    func testArchiveFileReaderStreamsDeflateAcrossInputChunksAndChecksSnapshot() throws {
        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("sample.zip")
        let out = directory.appendingPathComponent("out", isDirectory: true)
        let service = SafeZipArchiveService()
        var state: UInt32 = 1
        var payload = Data()
        for _ in 0..<256 {
            let block = (0..<512).map { _ in
                state = 1_664_525 &* state &+ 1_013_904_223
                return UInt8(truncatingIfNeeded: state >> 24)
            }
            payload.append(contentsOf: block)
            payload.append(contentsOf: block)
        }
        let entry = ArchiveInputEntry(relativePath: "data.bin", data: payload)
        try service.createArchive(entries: [entry]).write(to: url)
        let report = try service.inspect(fileURL: url)
        let descriptor = try XCTUnwrap(report.entries.first)
        XCTAssertTrue(report.isSafe)
        XCTAssertEqual(descriptor.compressionMethod, 8)
        XCTAssertGreaterThan(descriptor.compressedBytes, 64 * 1024)
        let files = try service.extractSafeArchive(fileURL: url, destinationRoot: out,
                                                  selectedEntryIDs: [descriptor.id], expected: report)
        let file = try XCTUnwrap(files.first)
        XCTAssertEqual(try Data(contentsOf: file), payload)

        let updated = ArchiveInputEntry(relativePath: entry.relativePath, data: Data("updated".utf8))
        try service.createArchive(entries: [updated]).write(to: url, options: .atomic)
        XCTAssertThrowsError(try service.extractSafeArchive(fileURL: url, destinationRoot: out,
                                                           selectedEntryIDs: [descriptor.id], expected: report)) {
            XCTAssertEqual($0 as? SafeZipError, .invalidArchive("archive_changed_since_inspection"))
        }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: out.path), ["sample"])
        XCTAssertEqual(try Data(contentsOf: file), payload)
    }

    func testArchiveWriterRejectsUnrepresentableZip32CountAndFilename() throws {
        let service = SafeZipArchiveService()
        let empty = ArchiveInputEntry(relativePath: "file.txt", data: Data())
        XCTAssertThrowsError(try service.createArchive(entries: Array(repeating: empty, count: Int(UInt16.max) + 1))) {
            XCTAssertEqual($0 as? SafeZipError, .invalidArchive("zip32_entry_count_exceeded"))
        }
        let longName = ArchiveInputEntry(relativePath: String(repeating: "é", count: 32_768), data: Data())
        XCTAssertThrowsError(try service.createArchive(entries: [longName])) {
            XCTAssertEqual($0 as? SafeZipError, .invalidArchive("zip32_entry_size_exceeded"))
        }
    }

    func testZipCreationUsesSamePerEntryAndCumulativeLimitsAsSourceReads() async throws {
        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = directory.appendingPathComponent("synthetic.txt")
        let sourceData = Data(repeating: 0x41, count: 12)
        try sourceData.write(to: source)
        let store = try ManagedBlobStore(mode: .memoryOnly)
        let repository = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: store)
        let asset = WeaveAsset(
            kind: .file, scopes: [.deskResident],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: source.path),
            contentFingerprint: "zip-budget-fixture", byteCount: 0
        )
        let policy = ZipSecurityPolicy(maxEntries: 2, maxTotalUncompressedBytes: 20, maxSingleEntryBytes: 16)
        var budget = ZipInputBudget(policy: policy)

        let first = try await AssetPayloadReader.readData(for: asset, repository: repository, zipBudget: budget)
        XCTAssertEqual(first.data, sourceData)
        try budget.add(UInt64(first.data.count))
        do {
            _ = try await AssetPayloadReader.readData(for: asset, repository: repository, zipBudget: budget)
            XCTFail("Expected running input budget to reject the second source")
        } catch {
            XCTAssertEqual(error as? SafeZipError, .securityViolation([.uncompressedBudgetExceeded(bytes: 24, limit: 20)]))
        }

        let zipper = SafeZipArchiveService()
        let entry = ArchiveInputEntry(relativePath: "input.txt", data: sourceData)
        XCTAssertThrowsError(try zipper.createArchive(entries: [entry, entry], policy: policy)) {
            XCTAssertEqual($0 as? SafeZipError, .securityViolation([.uncompressedBudgetExceeded(bytes: 24, limit: 20)]))
        }
        let oversized = ArchiveInputEntry(relativePath: "source.txt", data: Data(repeating: 0x42, count: 17))
        XCTAssertThrowsError(try zipper.createArchive(entries: [oversized], policy: policy)) {
            XCTAssertEqual($0 as? SafeZipError, .securityViolation([.uncompressedBudgetExceeded(bytes: 17, limit: 16)]))
        }
        XCTAssertThrowsError(try zipper.createArchive(entries: [entry, entry, entry], policy: policy)) {
            XCTAssertEqual($0 as? SafeZipError, .securityViolation([.entryCountExceeded(count: 3, limit: 2)]))
        }
        XCTAssertEqual(try Data(contentsOf: source), sourceData)
    }

    @MainActor
    func testZipPresetRejectsLargeSparseExternalReferenceBeforeBuildingArchive() async throws {
        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = directory.appendingPathComponent("sparse.bin")
        try Data().write(to: source)
        let logicalSize = ZipSecurityPolicy().maxSingleEntryBytes + 1
        let file = try FileHandle(forWritingTo: source)
        try file.truncate(atOffset: logicalSize)
        try file.close()
        let store = try ManagedBlobStore(mode: .memoryOnly)
        let repository = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: store)
        let engine = TaskEngine()
        let runner = FlowPresetRunner(repository: repository, taskEngine: engine)
        let asset = try await repository.upsert(WeaveAsset(
            kind: .file, scopes: [.deskResident],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: source.path),
            contentFingerprint: "zip-sparse-fixture", byteCount: 0
        ))

        let result = await runner.runBundleZipPreset(explicitAssetIDs: [asset.id])
        let snapshots = await engine.currentSnapshots()
        let managedBytes = try await store.totalManagedBytes()
        let inputSize = try source.resourceValues(forKeys: [.fileSizeKey]).fileSize
        XCTAssertNil(result)
        XCTAssertEqual(snapshots.first?.state, .failed)
        XCTAssertEqual(managedBytes, 0)
        XCTAssertEqual(inputSize, Int(logicalSize))
    }

    @MainActor
    func testToolboxEmptySelectionDoesNotExtractEverything() async throws {
        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let zipURL = directory.appendingPathComponent("fixture.zip")
        let outputDirectory = directory.appendingPathComponent("empty-selection")
        let zipper = SafeZipArchiveService()
        try zipper.createArchive(entries: [
            .init(relativePath: "first.txt", data: Data("first".utf8)),
            .init(relativePath: "second.txt", data: Data("second".utf8))
        ]).write(to: zipURL)
        let blobs = try ManagedBlobStore(mode: .memoryOnly)
        let repository = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobs)
        let store = ArchiveConvertStore(repository: repository, taskEngine: TaskEngine())

        store.inspectArchive(url: zipURL)
        XCTAssertTrue(store.isInspectingArchive)
        await store.awaitInspection()
        XCTAssertFalse(store.isInspectingArchive)
        XCTAssertEqual(store.selectedEntryIDs, ["first.txt", "second.txt"])
        store.selectedEntryIDs.removeAll()
        let published = await store.extractSelectedEntriesToDesk()
        let exported = await store.extractArchiveToFolder(destinationRoot: outputDirectory)
        XCTAssertTrue(published.isEmpty)
        XCTAssertTrue(exported.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: outputDirectory.path))
        let desk = try await repository.query(AssetQuery(scope: .deskResident))
        XCTAssertTrue(desk.isEmpty)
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

    func testImageConversionHandlesGrayscaleDownscaleAndBakesEXIFOrientationWhenStrippingMetadata() throws {
        let converter = ImageConversionService()

        // 1. Grayscale 1-channel image downscaling must succeed without CGContext colorSpace mismatch.
        let graySpace = CGColorSpaceCreateDeviceGray()
        guard let grayCtx = CGContext(
            data: nil,
            width: 160,
            height: 80,
            bitsPerComponent: 8,
            bytesPerRow: 160,
            space: graySpace,
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ), let grayCG = grayCtx.makeImage() else {
            XCTFail("Failed to build grayscale test CGImage")
            return
        }
        let grayPNGData = NSMutableData()
        guard let grayDest = CGImageDestinationCreateWithData(grayPNGData, UTType.png.identifier as CFString, 1, nil) else {
            XCTFail("Failed to create PNG destination")
            return
        }
        CGImageDestinationAddImage(grayDest, grayCG, nil)
        XCTAssertTrue(CGImageDestinationFinalize(grayDest))

        let convertedGray = try converter.convert(
            imageData: grayPNGData as Data,
            sourceName: "scan-gray.png",
            options: ImageConversionOptions(format: .png, maxPixelDimension: 80, stripMetadata: true)
        )
        XCTAssertEqual(convertedGray.pixelWidth, 80)
        XCTAssertEqual(convertedGray.pixelHeight, 40)

        // 2. EXIF orientation=6 (90° CW rotated, 120×60 raw) must bake pixels to 60×120 when stripMetadata=true.
        let rawRGB = try makeTestImageData(width: 120, height: 60)
        guard let src = CGImageSourceCreateWithData(rawRGB as CFData, nil),
              let srcCG = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
            XCTFail("Failed to decode RGB test image")
            return
        }
        let rotatedJPEG = NSMutableData()
        guard let rotDest = CGImageDestinationCreateWithData(rotatedJPEG, UTType.jpeg.identifier as CFString, 1, nil) else {
            XCTFail("Failed to create JPEG destination")
            return
        }
        let exifProps: [CFString: Any] = [
            kCGImagePropertyOrientation: CGImagePropertyOrientation.right.rawValue
        ]
        CGImageDestinationAddImage(rotDest, srcCG, exifProps as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(rotDest))

        let baked = try converter.convert(
            imageData: rotatedJPEG as Data,
            sourceName: "portrait-photo.jpg",
            options: ImageConversionOptions(format: .png, maxPixelDimension: nil, stripMetadata: true)
        )
        XCTAssertEqual(baked.pixelWidth, 60)
        XCTAssertEqual(baked.pixelHeight, 120)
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

        let bytesBeforeRepeat = try await blobStore.totalManagedBytes()
        let repeatedImage = await runner.runBatchImageConvertPreset(explicitAssetIDs: [imgAsset.id])
        let repeatedZip = await runner.runBundleZipPreset(explicitAssetIDs: [imgAsset.id, ocrAsset!.id])
        let bytesAfterRepeat = try await blobStore.totalManagedBytes()
        XCTAssertEqual(repeatedImage.map(\.id), convertedAssets.map(\.id))
        XCTAssertEqual(repeatedZip?.id, zipAsset?.id)
        XCTAssertEqual(bytesAfterRepeat, bytesBeforeRepeat)

        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = directory.appendingPathComponent("conversion.png")
        try pngData.write(to: source)
        let toolbox = ArchiveConvertStore(repository: repo, taskEngine: engine)
        toolbox.setSelectedImages([source])
        toolbox.conversionOptions = ImageConversionOptions(format: .jpeg, maxPixelDimension: 60, stripMetadata: true)
        let firstToolbox = await toolbox.convertSelectedFilesToDesk()
        let bytesWithToolbox = try await blobStore.totalManagedBytes()
        let repeatedToolbox = await toolbox.convertSelectedFilesToDesk()
        let bytesWithRepeatedToolbox = try await blobStore.totalManagedBytes()
        XCTAssertEqual(firstToolbox.count, 1)
        XCTAssertEqual(repeatedToolbox.map(\.id), firstToolbox.map(\.id))
        XCTAssertEqual(bytesWithRepeatedToolbox, bytesWithToolbox)
        XCTAssertEqual(try Data(contentsOf: source), pngData)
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
