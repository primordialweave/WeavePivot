import AppKit
import CoreGraphics
import Foundation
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

final class M5CompleteV01Tests: XCTestCase {
    private func makeTempDirectory() throws -> URL {
        let base = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("weavepivot-m5-v01-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(
            at: base,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        return base
    }

    private func makeTestImage(width: Int = 80, height: Int = 80) -> CGImage {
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
        ctx.setFillColor(CGColor(red: 0.95, green: 0.96, blue: 0.95, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        ctx.setFillColor(CGColor(red: 0.145, green: 0.565, blue: 0.431, alpha: 1.0))
        ctx.fill(CGRect(x: 10, y: 10, width: 20, height: 20))
        return ctx.makeImage()!
    }

    func testCursorShakeDetectorTriggersOnRapidHorizontalReversalsAndClampsPouchFrame() {
        var detector = CursorShakeDetector()

        // Vertical motion must never summon the pouch.
        XCTAssertFalse(detector.ingest(.init(point: CGPoint(x: 500, y: 500), timestamp: 1.00)))
        XCTAssertFalse(detector.ingest(.init(point: CGPoint(x: 502, y: 580), timestamp: 1.05)))
        XCTAssertFalse(detector.ingest(.init(point: CGPoint(x: 500, y: 500), timestamp: 1.10)))

        // Three horizontal reversals >= 22 pt inside 0.50 s trigger on the 3rd reversal.
        detector.reset()
        XCTAssertFalse(detector.ingest(.init(point: CGPoint(x: 400, y: 500), timestamp: 2.00)))
        XCTAssertFalse(detector.ingest(.init(point: CGPoint(x: 460, y: 502), timestamp: 2.06)))
        XCTAssertFalse(detector.ingest(.init(point: CGPoint(x: 410, y: 500), timestamp: 2.12))) // 1st reversal
        XCTAssertFalse(detector.ingest(.init(point: CGPoint(x: 470, y: 499), timestamp: 2.18))) // 2nd reversal
        XCTAssertTrue(detector.ingest(.init(point: CGPoint(x: 420, y: 501), timestamp: 2.24)))  // 3rd reversal triggers

        // Cooldown suppresses immediate re-trigger.
        XCTAssertFalse(detector.ingest(.init(point: CGPoint(x: 480, y: 500), timestamp: 2.30)))

        // Screen clamping keeps 88x88 pouch completely inside visible frame.
        let visible = CGRect(x: 0, y: 0, width: 1440, height: 875)
        let edgeFrame = CursorShakeDetector.pouchFrame(near: CGPoint(x: 1435, y: 870), visibleFrame: visible)
        XCTAssertEqual(edgeFrame.width, 88)
        XCTAssertEqual(edgeFrame.height, 88)
        XCTAssertTrue(visible.contains(edgeFrame))
    }

    func testCaptureSelectionGeometryResizedAndAnnotationUndoRedoRenders() {
        let bounds = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let start = CGRect(x: 200, y: 300, width: 120, height: 80)

        let grown = CaptureSelectionGeometry.resized(rect: start, dw: 40, dh: -20, within: bounds)
        XCTAssertEqual(grown.width, 160)
        XCTAssertEqual(grown.height, 60)

        let minClamped = CaptureSelectionGeometry.resized(rect: start, dw: -500, dh: -500, within: bounds)
        XCTAssertEqual(minClamped.width, CaptureSelectionGeometry.minimumSelectionPoints)
        XCTAssertEqual(minClamped.height, CaptureSelectionGeometry.minimumSelectionPoints)

        var doc = CaptureAnnotationDocument()
        XCTAssertFalse(doc.canUndo)
        doc.append(
            CaptureAnnotationItem(
                tool: .rectangle,
                startNormalized: CGPoint(x: 0.1, y: 0.1),
                endNormalized: CGPoint(x: 0.6, y: 0.6)
            )
        )
        doc.append(
            CaptureAnnotationItem(
                tool: .mosaic,
                startNormalized: CGPoint(x: 0.1, y: 0.1),
                endNormalized: CGPoint(x: 0.5, y: 0.5)
            )
        )
        XCTAssertEqual(doc.items.count, 2)
        XCTAssertTrue(doc.undo())
        XCTAssertEqual(doc.items.count, 1)
        XCTAssertTrue(doc.canRedo)
        XCTAssertTrue(doc.redo())
        XCTAssertEqual(doc.items.count, 2)

        let base = makeTestImage(width: 80, height: 80)
        let rendered = doc.render(onto: base)
        XCTAssertNotNil(rendered)
        XCTAssertEqual(rendered?.width, 80)
        XCTAssertEqual(rendered?.height, 80)
    }

    @MainActor
    func testClearingClipboardDragStagingRevokesOldProvidersAndPreservesDeskFiles() async throws {
        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let staging = directory.appendingPathComponent("clipboard-staging", isDirectory: true)
        let root = directory.appendingPathComponent("blobs", isDirectory: true)
        let repository = try SQLiteAssetRepository(
            mode: .persistent(databaseURL: directory.appendingPathComponent("database/weavepivot.sqlite")),
            blobStore: ManagedBlobStore(mode: .persistent(rootURL: root))
        )
        let data = try XCTUnwrap(NSBitmapImageRep(cgImage: makeTestImage()).representation(using: .png, properties: [:]))
        let blob = UUID()
        let asset = WeaveAsset(
            kind: .image, scopes: [.clipboardHistory],
            payloadLocation: .managedBlob(blobID: blob, fileExtension: "png"),
            contentFingerprint: "clear-drag-fixture", byteCount: Int64(data.count)
        )
        _ = try await repository.publishManagedAssets([
            .init(asset: asset, title: "Synthetic clipboard image", searchText: "Fixture", blobData: data)
        ])
        let delivered = ClipboardDragProviderFactory.makeItemProvider(for: asset, repository: repository, stagingDirectory: staging)
        let stale = ClipboardDragProviderFactory.makeItemProvider(for: asset, repository: repository, stagingDirectory: staging)

        func loadFile(_ provider: NSItemProvider) async -> Data? {
            await withCheckedContinuation { continuation in
                _ = provider.loadFileRepresentation(forTypeIdentifier: UTType.fileURL.identifier) { url, _ in
                    continuation.resume(returning: url.flatMap { try? Data(contentsOf: $0) })
                }
            }
        }

        let received = await loadFile(delivered)
        XCTAssertEqual(received, data)
        let appCopy = staging.appendingPathComponent("\(blob.uuidString).png")
        XCTAssertEqual(try Data(contentsOf: appCopy), data)
        let deskBlob = UUID()
        let deskLegacy = staging.appendingPathComponent("\(deskBlob.uuidString).png")
        let external = directory.appendingPathComponent("synthetic-original.png")
        try data.write(to: deskLegacy)
        try data.write(to: external)
        let unrelated = staging.appendingPathComponent("unrelated.png")
        try data.write(to: unrelated)
        let symlink = staging.appendingPathComponent("\(UUID().uuidString).png")
        try FileManager.default.createSymbolicLink(at: symlink, withDestinationURL: external)

        try await ClipboardDragProviderFactory.clearStagedFiles(preservingBlobIDs: [deskBlob], stagingDirectory: staging)
        XCTAssertFalse(FileManager.default.fileExists(atPath: appCopy.path))
        XCTAssertEqual(try Data(contentsOf: deskLegacy), data)
        XCTAssertEqual(try Data(contentsOf: unrelated), data)
        XCTAssertEqual(try Data(contentsOf: symlink), data)
        XCTAssertEqual(try Data(contentsOf: external), data)
        let rejected = await loadFile(stale)
        XCTAssertNil(rejected)
        XCTAssertFalse(FileManager.default.fileExists(atPath: appCopy.path))

        let fresh = ClipboardDragProviderFactory.makeItemProvider(for: asset, repository: repository, stagingDirectory: staging)
        let afterClear = await loadFile(fresh)
        XCTAssertEqual(afterClear, data)
        await repository.close()
    }

    @MainActor
    func testGoldenWeftNativeDragContainsImageBytesAndReadableFileURL() async throws {
        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = try SQLiteAssetRepository(
            mode: .persistent(databaseURL: directory.appendingPathComponent("library.sqlite")),
            blobStore: ManagedBlobStore(mode: .persistent(rootURL: directory.appendingPathComponent("blobs")))
        )
        let board = NSPasteboard(name: .init("weavepivot.unit.drag.\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        let store = ClipboardStore(
            repository: repository,
            broker: PasteboardBroker(board: board),
            quickLookController: ClipboardQuickLookController(stagingDirectory: directory.appendingPathComponent("quicklook"))
        )
        defer { try? FileManager.default.removeItem(at: store.dragStagingDirectory) }
        let png = try XCTUnwrap(NSBitmapImageRep(cgImage: makeTestImage()).representation(using: .png, properties: [:]))
        let asset = WeaveAsset(
            kind: .image, scopes: [.clipboardHistory],
            payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "png"),
            contentFingerprint: "golden-weft-drag-fixture"
        )
        _ = try await repository.publishManagedAssets([
            .init(asset: asset, title: "Synthetic image", searchText: "Fixture", blobData: png)
        ])

        let items = await store.makeNativeDragItems(for: asset)
        let item = try XCTUnwrap(items.first)
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(item.data(forType: .png), png)
        let urlString = try XCTUnwrap(item.string(forType: .fileURL))
        let url = try XCTUnwrap(URL(string: urlString))
        XCTAssertTrue(url.isFileURL)
        XCTAssertEqual(try Data(contentsOf: url), png)
        XCTAssertEqual(url.pathExtension, "png")
        XCTAssertEqual(url.deletingLastPathComponent().path, store.dragStagingDirectory.path)

        XCTAssertTrue(board.writeObjects(items))
        let readURLs = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]
        XCTAssertEqual(readURLs, [url])

        let cancelled = Task { @MainActor in await store.makeNativeDragItems(for: asset).isEmpty }
        cancelled.cancel()
        let cancelledWithoutItems = await cancelled.value
        XCTAssertTrue(cancelledWithoutItems)

        store.setMistEnabled(true)
        let privateItems = await store.makeNativeDragItems(for: asset)
        XCTAssertTrue(privateItems.isEmpty)
        store.setMistEnabled(false)
        await store.clearClipboardHistory()
        let staleItems = await store.makeNativeDragItems(for: asset)
        XCTAssertTrue(staleItems.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    @MainActor
    func testGoldenWeftRichTextNativeDragAndItemProviderOmitFileURLAndAllowGenericOperation() async throws {
        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = try SQLiteAssetRepository(
            mode: .persistent(databaseURL: directory.appendingPathComponent("library.sqlite")),
            blobStore: ManagedBlobStore(mode: .persistent(rootURL: directory.appendingPathComponent("blobs")))
        )
        let board = NSPasteboard(name: .init("weavepivot.unit.drag.richtext.\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        let store = ClipboardStore(
            repository: repository,
            broker: PasteboardBroker(board: board),
            quickLookController: ClipboardQuickLookController(stagingDirectory: directory.appendingPathComponent("quicklook"))
        )
        defer { try? FileManager.default.removeItem(at: store.dragStagingDirectory) }

        let rtfPlain = "Synthetic rich text drag fixture"
        let rtfData = try XCTUnwrap(
            NSAttributedString(string: rtfPlain).data(
                from: NSRange(location: 0, length: rtfPlain.utf16.count),
                documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]
            )
        )
        let rtfBlobID = UUID()
        let rtfAsset = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .managedBlob(blobID: rtfBlobID, fileExtension: "rtf"),
            contentFingerprint: "golden-weft-rtf-fixture",
            byteCount: Int64(rtfData.count)
        )
        let htmlPlain = "Synthetic html drag fixture"
        let htmlData = Data("<html><body><p>\(htmlPlain)</p></body></html>".utf8)
        let htmlBlobID = UUID()
        let htmlAsset = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .managedBlob(blobID: htmlBlobID, fileExtension: "html"),
            contentFingerprint: "golden-weft-html-fixture",
            byteCount: Int64(htmlData.count)
        )
        let inlineAsset = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("Synthetic inline drag fixture"),
            contentFingerprint: "golden-weft-inline-fixture"
        )
        let png = try XCTUnwrap(NSBitmapImageRep(cgImage: makeTestImage()).representation(using: .png, properties: [:]))
        let imageAsset = WeaveAsset(
            kind: .image,
            scopes: [.clipboardHistory],
            payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "png"),
            contentFingerprint: "golden-weft-image-mask-fixture"
        )
        _ = try await repository.publishManagedAssets([
            .init(asset: rtfAsset, title: rtfPlain, searchText: rtfPlain, blobData: rtfData),
            .init(asset: htmlAsset, title: htmlPlain, searchText: htmlPlain, blobData: htmlData),
            .init(asset: imageAsset, title: "Synthetic image", searchText: "Fixture", blobData: png)
        ])
        _ = try await repository.upsert(inlineAsset)

        let rtfItems = await store.makeNativeDragItems(for: rtfAsset)
        let rtfItem = try XCTUnwrap(rtfItems.first)
        XCTAssertEqual(rtfItems.count, 1)
        XCTAssertEqual(rtfItem.data(forType: .rtf), rtfData)
        XCTAssertEqual(rtfItem.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines), rtfPlain)
        XCTAssertNil(rtfItem.string(forType: .fileURL))
        XCTAssertFalse(rtfItem.types.contains(.fileURL))
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.dragStagingDirectory.appendingPathComponent("\(rtfBlobID.uuidString).rtf").path))
        XCTAssertEqual(PasteboardBroker.outboundDragOperationMask(for: rtfItems), [.copy, .generic])

        board.clearContents()
        XCTAssertTrue(board.writeObjects(rtfItems))
        let rtfURLs = (board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
        XCTAssertTrue(rtfURLs.isEmpty)
        let rtfStrings = (board.readObjects(forClasses: [NSString.self]) as? [String]) ?? []
        XCTAssertEqual(rtfStrings.first?.trimmingCharacters(in: .whitespacesAndNewlines), rtfPlain)

        let htmlItems = await store.makeNativeDragItems(for: htmlAsset)
        let htmlItem = try XCTUnwrap(htmlItems.first)
        XCTAssertEqual(htmlItem.data(forType: .html), htmlData)
        XCTAssertTrue(htmlItem.string(forType: .string)?.contains(htmlPlain) == true)
        XCTAssertNil(htmlItem.string(forType: .fileURL))
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.dragStagingDirectory.appendingPathComponent("\(htmlBlobID.uuidString).html").path))
        XCTAssertEqual(PasteboardBroker.outboundDragOperationMask(for: htmlItems), [.copy, .generic])

        let inlineItems = await store.makeNativeDragItems(for: inlineAsset)
        XCTAssertEqual(inlineItems.first?.string(forType: .string), "Synthetic inline drag fixture")
        XCTAssertNil(inlineItems.first?.string(forType: .fileURL))
        XCTAssertEqual(PasteboardBroker.outboundDragOperationMask(for: inlineItems), [.copy, .generic])

        let provider = ClipboardDragProviderFactory.makeItemProvider(
            for: rtfAsset,
            repository: repository,
            stagingDirectory: store.dragStagingDirectory
        )
        XCTAssertFalse(provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier))
        XCTAssertTrue(provider.hasItemConformingToTypeIdentifier(UTType.rtf.identifier))
        XCTAssertTrue(provider.hasItemConformingToTypeIdentifier(UTType.utf8PlainText.identifier))

        let imageItems = await store.makeNativeDragItems(for: imageAsset)
        XCTAssertNotNil(imageItems.first?.string(forType: .fileURL))
        XCTAssertEqual(PasteboardBroker.outboundDragOperationMask(for: imageItems), .copy)

        await repository.close()
    }

    @MainActor
    func testGoldenWeftNativeDragPreservesExternalFilesAndRepresentsEachBundleMember() async throws {
        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let board = NSPasteboard(name: .init("weavepivot.unit.drag.\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        let store = ClipboardStore(
            repository: repository,
            broker: PasteboardBroker(board: board),
            quickLookController: ClipboardQuickLookController(stagingDirectory: directory.appendingPathComponent("quicklook"))
        )
        let fixtureData = Data("Synthetic file content".utf8)
        let first = directory.appendingPathComponent("first file.txt")
        let second = directory.appendingPathComponent("second file.txt")
        let missing = directory.appendingPathComponent("missing file.txt")
        try fixtureData.write(to: first)
        try fixtureData.write(to: second)
        let bundle = WeaveAsset(
            kind: .file, scopes: [.clipboardHistory],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: first.path),
            contentFingerprint: "golden-weft-external-bundle",
            bundledFilePaths: [first.path, missing.path, second.path]
        )
        let missingFile = WeaveAsset(
            kind: .file, scopes: [.clipboardHistory],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: missing.path),
            contentFingerprint: "golden-weft-missing-external-file"
        )
        _ = try await repository.upsert(bundle)
        _ = try await repository.upsert(missingFile)

        let items = await store.makeNativeDragItems(for: bundle)
        XCTAssertEqual(items.map { $0.string(forType: .fileURL) }, [first.absoluteString, second.absoluteString])
        let missingItems = await store.makeNativeDragItems(for: missingFile)
        XCTAssertTrue(missingItems.isEmpty)

        await store.clearClipboardHistory()
        XCTAssertEqual(try Data(contentsOf: first), fixtureData)
        XCTAssertEqual(try Data(contentsOf: second), fixtureData)
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.dragStagingDirectory.path))
    }

    @MainActor
    func testMemoryOnlyClipboardPreviewAndDragKeepSessionPayloadsInMemory() async throws {
        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let staging = directory.appendingPathComponent("staging", isDirectory: true)
        let blobs = try ManagedBlobStore(mode: .memoryOnly)
        let repository = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobs)
        let preview = ClipboardQuickLookController(stagingDirectory: staging)
        let text = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("Session clipboard fixture"),
            contentFingerprint: "session-inline"
        )
        let photoID = UUID()
        let png = try XCTUnwrap(NSBitmapImageRep(cgImage: makeTestImage()).representation(using: .png, properties: [:]))
        let photoFingerprint = try await repository.storeManagedBlob(id: photoID, data: png, fileExtension: "png")
        let photo = WeaveAsset(
            kind: .image,
            scopes: [.clipboardHistory],
            payloadLocation: .managedBlob(blobID: photoID, fileExtension: "png"),
            contentFingerprint: photoFingerprint
        )

        let preparedText = await preview.preparePreviewURL(for: text, repository: repository)
        let preparedPhoto = await preview.preparePreviewURL(for: photo, repository: repository)
        XCTAssertNil(preparedText)
        XCTAssertNil(preparedPhoto)
        let textPreview = await preview.makeMemoryPreviewContent(for: text, repository: repository)
        guard case .text(let string) = textPreview else { return XCTFail("Missing in-memory text content") }
        XCTAssertEqual(string, text.readableText)
        let photoPreview = await preview.makeMemoryPreviewContent(for: photo, repository: repository)
        guard case .image(let image) = photoPreview else { return XCTFail("Missing in-memory image content") }
        XCTAssertFalse(image.size == .zero)

        let provider = ClipboardDragProviderFactory.makeItemProvider(for: photo, repository: repository, stagingDirectory: staging)
        XCTAssertFalse(provider.registeredTypeIdentifiers.contains(UTType.fileURL.identifier))
        let bytes: Data = try await withCheckedThrowingContinuation { continuation in
            _ = provider.loadDataRepresentation(forTypeIdentifier: UTType.png.identifier) { data, error in
                if let data {
                    continuation.resume(returning: data)
                } else {
                    continuation.resume(throwing: error ?? CocoaError(.fileReadUnknown))
                }
            }
        }
        XCTAssertEqual(bytes, png)
        XCTAssertFalse(FileManager.default.fileExists(atPath: staging.path))

        let board = NSPasteboard(name: .init("weavepivot.unit.drag.\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        let store = ClipboardStore(repository: repository, broker: PasteboardBroker(board: board))
        _ = try await repository.upsert(photo)
        let nativeItems = await store.makeNativeDragItems(for: photo)
        XCTAssertEqual(nativeItems.count, 1)
        XCTAssertEqual(nativeItems.first?.data(forType: .png), png)
        XCTAssertNil(nativeItems.first?.string(forType: .fileURL))
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.dragStagingDirectory.path))
    }

    @MainActor
    func testMemoryPreviewUsesCustomStageWindowAndMistClearsContent() async throws {
        _ = NSApplication.shared
        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let staging = directory.appendingPathComponent("preview")
        let controller = ClipboardQuickLookController(stagingDirectory: staging)
        let repository = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let asset = WeaveAsset(
            kind: .text, scopes: [.clipboardHistory], payloadLocation: .inlineText("Synthetic session text"),
            contentFingerprint: "session-preview-window"
        )
        var renderedView: NSView?
        controller.memoryPreviewRenderer = { request, close in
            XCTAssertEqual(request.origin, .floatingStage)
            let view = NSHostingView(rootView: JadeMemoryPreviewView(request: request, closeTitle: "Close", onClose: close))
            view.sizingOptions = []
            renderedView = view
            return view
        }
        defer { controller.cleanUpStagedFiles() }

        let opened = await controller.present(asset: asset, repository: repository, origin: .floatingStage)
        XCTAssertTrue(opened)
        let panel = try XCTUnwrap(renderedView?.window as? NSPanel)
        XCTAssertTrue(panel.isVisible)
        XCTAssertTrue(panel.canBecomeKey)
        XCTAssertFalse(panel.styleMask.contains(.titled))
        XCTAssertFalse(panel.isOpaque)

        controller.setMistEnabled(true)
        XCTAssertFalse(panel.isVisible)
        XCTAssertNil(panel.contentView)
        XCTAssertFalse(FileManager.default.fileExists(atPath: staging.path))
    }

    @MainActor
    func testMistClosesStagingAndBlocksAllClipboardPreviewEntryPoints() async throws {
        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let durableBlobs = try ManagedBlobStore(mode: .persistent(rootURL: directory.appendingPathComponent("blobs")))
        let persistent = try SQLiteAssetRepository(
            mode: .persistent(databaseURL: directory.appendingPathComponent("library.sqlite")),
            blobStore: durableBlobs
        )
        let session = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let preview = ClipboardQuickLookController(stagingDirectory: directory.appendingPathComponent("staging"))
        let asset = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("Private preview fixture"),
            contentFingerprint: "mist-preview-race"
        )
        let prepared = await preview.preparePreviewURL(for: asset, repository: persistent)
        let staged = try XCTUnwrap(prepared)
        XCTAssertTrue(FileManager.default.fileExists(atPath: staged.path))

        preview.setMistEnabled(true)
        XCTAssertFalse(FileManager.default.fileExists(atPath: staged.path))
        let persistentOpened = await preview.present(asset: asset, repository: persistent)
        let sessionOpened = await preview.toggle(asset: asset, repository: session)
        let maskedStaging = await preview.preparePreviewURL(for: asset, repository: persistent)
        XCTAssertFalse(persistentOpened)
        XCTAssertFalse(sessionOpened)
        XCTAssertNil(maskedStaging)

        preview.setMistEnabled(false)
        let reopenedStaging = await preview.preparePreviewURL(for: asset, repository: persistent)
        XCTAssertEqual(reopenedStaging, staged)
        preview.cleanUpStagedFiles()
    }

    @MainActor
    func testDeskStoreCopyExternalFilesOnImportCreatesManagedBlobAndPreservesOriginal() async throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let externalFile = tempDir.appendingPathComponent("design-note.txt")
        let payload = Data("WeavePivot zero-copy vs managed copy check".utf8)
        try payload.write(to: externalFile)

        let blobStore = try ManagedBlobStore(mode: .persistent(rootURL: tempDir.appendingPathComponent("Blobs")))
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobStore)
        let desk = DeskStore(repository: repo, taskEngine: TaskEngine())

        // Default is 0B copy external reference.
        let refImported = await desk.ingestDroppedURLs([externalFile])
        XCTAssertEqual(refImported.count, 1)
        XCTAssertTrue(refImported[0].payloadLocation.isExternalUserFile)

        // Switching copyExternalFilesOnImport = true creates a managed copy and deleting Desk entry never removes original.
        desk.copyExternalFilesOnImport = true
        let copyImported = await desk.ingestDroppedURLs([externalFile])
        XCTAssertEqual(copyImported.count, 1)
        guard let blobID = copyImported[0].payloadLocation.ownedBlobID else {
            return XCTFail("Expected managedBlob when copyExternalFilesOnImport is enabled")
        }
        let storedBytes = try await repo.readManagedBlob(id: blobID, fileExtension: "txt")
        XCTAssertEqual(storedBytes, payload)

        await desk.removeAssets(ids: Set(copyImported.map(\.id)))
        XCTAssertTrue(FileManager.default.fileExists(atPath: externalFile.path))
    }

    @MainActor
    func testPluginDisableStopsLivePasteboardBrokerAndSettingsDecodesLegacyPreferences() async throws {
        let boardName = NSPasteboard.Name("com.willxue.pw.weavepivot.unit.\(UUID().uuidString)")
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: try ManagedBlobStore(mode: .memoryOnly))
        let clipboardStore = ClipboardStore(repository: repo, broker: PasteboardBroker(board: NSPasteboard(name: boardName)))
        let plugin = ClipboardPlugin(store: clipboardStore, liveMonitoring: true)
        let registry = PluginRegistry()

        try await registry.register(plugin)
        _ = await registry.activateAllEnabled()
        XCTAssertTrue(clipboardStore.broker.isRunning)

        try await registry.setEnabled(false, id: ClipboardPlugin.pluginID)
        let disabled = await registry.snapshot(id: ClipboardPlugin.pluginID)
        XCTAssertEqual(disabled?.state, .disabled)
        XCTAssertFalse(clipboardStore.broker.isRunning)

        try await registry.setEnabled(true, id: ClipboardPlugin.pluginID)
        let enabled = await registry.snapshot(id: ClipboardPlugin.pluginID)
        XCTAssertEqual(enabled?.state, .active)
        XCTAssertTrue(clipboardStore.broker.isRunning)

        await registry.deactivateAll()
        XCTAssertFalse(clipboardStore.broker.isRunning)

        // Legacy settings JSON without `disabledPluginIDs` must still decode cleanly.
        let encodedSample = try JSONEncoder().encode(PersistedPreferences(language: .zhHans))
        var jsonObject = try XCTUnwrap(try JSONSerialization.jsonObject(with: encodedSample) as? [String: Any])
        jsonObject.removeValue(forKey: "disabledPluginIDs")
        let legacyJSON = try JSONSerialization.data(withJSONObject: jsonObject)
        let decodedLegacy = try JSONDecoder().decode(PersistedPreferences.self, from: legacyJSON)
        XCTAssertEqual(decodedLegacy.disabledPluginIDs, [])
        XCTAssertEqual(decodedLegacy.language, .zhHans)

        // Round-trip persistence of disabled plugins + Desk copy toggle.
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let settingsURL = tempDir.appendingPathComponent("Preferences/settings.json")
        let settingsStore = SettingsStore(mode: .persistent(fileURL: settingsURL))
        var updatedSettings = UserSettings.defaults
        updatedSettings.deskCopyExternalFilesOnImport = true
        _ = try settingsStore.update { prefs in
            prefs.userSettings = updatedSettings
            prefs.disabledPluginIDs = [CapturePlugin.pluginID]
        }

        let reloaded = SettingsStore(mode: .persistent(fileURL: settingsURL))
        XCTAssertEqual(reloaded.current.disabledPluginIDs, [CapturePlugin.pluginID])
        XCTAssertTrue(reloaded.current.userSettings.deskCopyExternalFilesOnImport)
    }

    @MainActor
    func testQuickLookPurgeRemovesOrphanedPriorSessionFilesAndPreservesExternalSymlinkTargets() async throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let staging = dir.appendingPathComponent("ql-staging", isDirectory: true)
        try FileManager.default.createDirectory(
            at: staging,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )

        let orphanText = staging.appendingPathComponent("\(UUID().uuidString).txt")
        let orphanImage = staging.appendingPathComponent("\(UUID().uuidString).png")
        let external = dir.appendingPathComponent("external-user-file.txt")
        let symlink = staging.appendingPathComponent("\(UUID().uuidString).txt")
        let unrelated = staging.appendingPathComponent("keep-note.txt")
        try Data("orphan secret".utf8).write(to: orphanText)
        try Data([0x89, 0x50, 0x4E, 0x47]).write(to: orphanImage)
        try Data("user original".utf8).write(to: external)
        try FileManager.default.createSymbolicLink(at: symlink, withDestinationURL: external)
        try Data("unrelated".utf8).write(to: unrelated)

        // Fresh controller simulates app restart / crash recovery where `stagedFileURLs` is empty.
        let controller = ClipboardQuickLookController(stagingDirectory: staging)
        try controller.purgeStagedFiles()

        XCTAssertFalse(FileManager.default.fileExists(atPath: orphanText.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: orphanImage.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: external.path))
        XCTAssertEqual(try Data(contentsOf: external), Data("user original".utf8))
        XCTAssertTrue(FileManager.default.fileExists(atPath: unrelated.path))

        // Verify staged file is created with strict 0o600 permissions.
        let durableBlobs = try ManagedBlobStore(mode: .persistent(rootURL: dir.appendingPathComponent("blobs")))
        let repo = try SQLiteAssetRepository(
            mode: .persistent(databaseURL: dir.appendingPathComponent("lib.sqlite")),
            blobStore: durableBlobs
        )
        let asset = WeaveAsset(
            kind: .text,
            scopes: [.clipboardHistory],
            payloadLocation: .inlineText("Sensitive preview text"),
            contentFingerprint: "ql-perm-test"
        )
        let preparedURL = await controller.preparePreviewURL(for: asset, repository: repo)
        let stagedURL = try XCTUnwrap(preparedURL)
        let attrs = try FileManager.default.attributesOfItem(atPath: stagedURL.path)
        let posix = (attrs[.posixPermissions] as? NSNumber)?.uint16Value
        XCTAssertEqual(posix, 0o600)

        controller.purgeStagedFiles(matchingIDs: [asset.id])
        XCTAssertFalse(FileManager.default.fileExists(atPath: stagedURL.path))
        await repo.close()
    }

    @MainActor
    func testDeskDragStagingUsesSafePermissionsAndCleansUpOnClearAndRemoval() async throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let staging = dir.appendingPathComponent("desk-drag-staging", isDirectory: true)
        let blobs = try ManagedBlobStore(mode: .persistent(rootURL: dir.appendingPathComponent("blobs")))
        let repo = try SQLiteAssetRepository(
            mode: .persistent(databaseURL: dir.appendingPathComponent("lib.sqlite")),
            blobStore: blobs
        )
        let blobID = UUID()
        let payload = try XCTUnwrap(NSBitmapImageRep(cgImage: makeTestImage()).representation(using: .png, properties: [:]))
        let asset = WeaveAsset(
            kind: .image,
            scopes: [.deskResident],
            payloadLocation: .managedBlob(blobID: blobID, fileExtension: "png"),
            contentFingerprint: "desk-drag-safe",
            byteCount: Int64(payload.count)
        )
        _ = try await repo.publishManagedAssets([
            .init(asset: asset, title: "Desk image", searchText: "desk", blobData: payload)
        ])

        let provider = DeskDragProviderFactory.makeItemProvider(
            for: asset,
            repository: repo,
            stagingDirectory: staging
        )
        let loadedData: Data? = await withCheckedContinuation { continuation in
            _ = provider.loadFileRepresentation(forTypeIdentifier: UTType.fileURL.identifier) { url, _ in
                continuation.resume(returning: url.flatMap { try? Data(contentsOf: $0) })
            }
        }
        XCTAssertEqual(loadedData, payload)
        let stagedFile = staging.appendingPathComponent("\(blobID.uuidString).png")
        XCTAssertTrue(FileManager.default.fileExists(atPath: stagedFile.path))
        let attrs = try FileManager.default.attributesOfItem(atPath: stagedFile.path)
        XCTAssertEqual((attrs[.posixPermissions] as? NSNumber)?.uint16Value, 0o600)

        try await DeskDragProviderFactory.clearStagedFiles(removingBlobIDs: [blobID], stagingDirectory: staging)
        XCTAssertFalse(FileManager.default.fileExists(atPath: stagedFile.path))
        await repo.close()
    }

    @MainActor
    func testMemoryFallbackClipboardStoreWorksWithoutForceUnwrapAndUsesProvidedPasteboard() async throws {
        let board = NSPasteboard(name: .init("com.willxue.pw.weavepivot.test.fallback.\(UUID().uuidString)"))
        board.clearContents()
        let store = ClipboardStore.makeMemoryFallback(
            board: board,
            degradedReason: "Simulated persistent storage failure"
        )
        XCTAssertTrue(store.isMemoryOnly)
        XCTAssertEqual(store.lastErrorSummary, "Simulated persistent storage failure")
        XCTAssertTrue(store.broker.board === board)

        let snippet = await store.createSnippet(text: "Fallback memory item")
        XCTAssertNotNil(snippet)
        XCTAssertEqual(store.items.count, 1)
        XCTAssertTrue(store.copyText("Fallback writeback"))
        XCTAssertEqual(board.string(forType: .string), "Fallback writeback")
    }
}
