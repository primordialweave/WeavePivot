import AppKit
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import WeaveDeskPlugin
import WeaveFlowEngine
import WeaveKernelCore
import WeavePluginKit
import WeaveServices

@MainActor
final class DeskTransferTests: XCTestCase {
    func testDropPreservesOrderPrefersFileAndKeepsRawImageAndLinkRepresentations() async throws {
        let repository = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let store = DeskStore(repository: repository, taskEngine: TaskEngine())
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = directory.appendingPathComponent("fixture.txt")
        try Data("external".utf8).write(to: source)
        let file = NSItemProvider(object: source as NSURL)
        file.registerObject("preview only" as NSString, visibility: .all)
        let imageBytes = try makePNG()
        let image = provider(.png, data: imageBytes)
        let text = NSItemProvider(object: "plain fixture" as NSString)
        let link = NSItemProvider(object: try XCTUnwrap(URL(string: "https://example.invalid/fixture")) as NSURL)

        let imported = await store.ingestDroppedProviders([file, text, image, link])
        XCTAssertEqual(imported.map(\.kind), [.file, .text, .image, .link])
        guard imported.count == 4 else { return }
        XCTAssertEqual(imported[0].allExternalFilePaths, [source.resolvingSymlinksInPath().path])
        XCTAssertEqual(imported[1].readableText, "plain fixture")
        XCTAssertEqual(imported[3].readableText, "https://example.invalid/fixture")
        guard case .managedBlob(let id, let ext) = imported[2].payloadLocation else { return XCTFail("Missing managed image") }
        let bytes = try await repository.readManagedBlob(id: id, fileExtension: ext)
        XCTAssertEqual(bytes, imageBytes)
        XCTAssertEqual(try Data(contentsOf: source), Data("external".utf8))

        let corrupt = provider(.png, data: Data([1, 2, 3]))
        corrupt.registerObject("fallback" as NSString, visibility: .all)
        let recovered = await store.ingestDroppedProviders([corrupt])
        XCTAssertEqual(recovered.first?.readableText, "fallback")

        let limited = await DeskTransferInput.read([text], limit: 2, canRead: { true })
        XCTAssertTrue(limited.isEmpty)
        let sensitive = provider(UTType(importedAs: "org.nspasteboard.ConcealedType"), data: Data([1]))
        sensitive.registerObject("concealed" as NSString, visibility: .all)
        let rejected = await store.ingestDroppedProviders([text, sensitive])
        XCTAssertTrue(rejected.isEmpty)
        store.setMistEnabled(true)
        let blocked = await store.ingestDroppedProviders([text])
        XCTAssertTrue(blocked.isEmpty)
        await repository.close()
    }

    func testSelectionPreparesOneItemPerFileMemberInVisibleOrderAndCommitsOnlyOnce() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let store = DeskStore(repository: repository, taskEngine: TaskEngine())
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let broker = PasteboardBroker(board: board)
        store.transferBroker = broker
        let files = ["one.txt", "two.txt"].map { directory.appendingPathComponent($0) }
        for file in files { try Data(file.lastPathComponent.utf8).write(to: file) }
        let bundle = WeaveAsset(
            kind: .file, scopes: [.deskResident],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: files[0].path),
            contentFingerprint: "fixture-file-bundle", updatedAt: Date(timeIntervalSince1970: 3),
            bundledFilePaths: files.map(\.path)
        )
        let link = WeaveAsset(
            kind: .link, scopes: [.deskResident], payloadLocation: .inlineText("https://example.invalid/"),
            contentFingerprint: "fixture-link", updatedAt: Date(timeIntervalSince1970: 2)
        )
        let text = WeaveAsset(
            kind: .text, scopes: [.deskResident], payloadLocation: .inlineText("fixture"),
            contentFingerprint: "fixture-text", updatedAt: Date(timeIntervalSince1970: 1)
        )
        for asset in [text, link, bundle] { _ = try await repository.upsert(asset) }
        await store.reload()
        store.selection.selectAll([bundle.id, link.id])
        XCTAssertEqual(store.transferSelection(startingAt: text).map(\.id), [text.id])
        XCTAssertEqual(store.transferSelection(startingAt: link).map(\.id), [bundle.id, link.id])
        let writers = await store.prepareTransferItems(store.transferSelection(startingAt: link), broker: broker, forDrag: true)
        XCTAssertEqual(writers.compactMap { $0.string(forType: .fileURL) }, files.map(\.absoluteString))
        XCTAssertEqual(writers.last?.string(forType: .URL), "https://example.invalid/")
        XCTAssertTrue(writers.allSatisfy { $0.types.contains(.init(DeskTransferInput.deskDragMarker)) })

        let copied = await store.copySelectionToPasteboard()
        XCTAssertTrue(copied)
        XCTAssertEqual(board.pasteboardItems?.count, 3)
        XCTAssertEqual(board.pasteboardItems?.compactMap { $0.string(forType: .fileURL) }, files.map(\.absoluteString))
        XCTAssertEqual(board.pasteboardItems?.last?.string(forType: .string), "https://example.invalid/")
        XCTAssertTrue(broker.pollOnce().isEmpty)
        XCTAssertFalse(board.pasteboardItems?.contains { $0.types.contains(.init(DeskTransferInput.deskDragMarker)) } ?? true)

        try FileManager.default.removeItem(at: files[1])
        let generation = board.changeCount
        let missing = await store.copySelectionToPasteboard()
        XCTAssertFalse(missing)
        XCTAssertEqual(board.changeCount, generation)
        XCTAssertEqual(try Data(contentsOf: files[0]), Data("one.txt".utf8))
        store.setMistEnabled(true)
        let masked = await store.prepareTransferItems([link], broker: broker, forDrag: true)
        XCTAssertTrue(masked.isEmpty)
        await repository.close()
    }

    func testDeskDragRichTextManagedBlobOmitsFileURLAndPreservesRichAndPlainText() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = try SQLiteAssetRepository(
            mode: .persistent(databaseURL: directory.appendingPathComponent("library.sqlite")),
            blobStore: ManagedBlobStore(mode: .persistent(rootURL: directory.appendingPathComponent("blobs")))
        )
        let board = NSPasteboard(name: .init("weavepivot.desk.richtext.\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        let broker = PasteboardBroker(board: board)
        let store = DeskStore(repository: repository, taskEngine: TaskEngine())
        defer { try? FileManager.default.removeItem(at: store.dragStagingDirectory) }

        let plain = "Desk rich text drag fixture"
        let rtfData = try XCTUnwrap(
            NSAttributedString(string: plain).data(
                from: NSRange(location: 0, length: plain.utf16.count),
                documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]
            )
        )
        let blobID = UUID()
        let rtfAsset = WeaveAsset(
            kind: .text,
            scopes: [.deskResident],
            payloadLocation: .managedBlob(blobID: blobID, fileExtension: "rtf"),
            contentFingerprint: "desk-richtext-fixture",
            byteCount: Int64(rtfData.count)
        )
        _ = try await repository.publishManagedAssets([
            .init(asset: rtfAsset, title: plain, searchText: plain, blobData: rtfData)
        ])

        let writers = await store.prepareTransferItems([rtfAsset], broker: broker, forDrag: true)
        let item = try XCTUnwrap(writers.first)
        XCTAssertEqual(writers.count, 1)
        XCTAssertEqual(item.data(forType: .rtf), rtfData)
        XCTAssertEqual(item.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines), plain)
        XCTAssertNil(item.string(forType: .fileURL))
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.dragStagingDirectory.appendingPathComponent("\(blobID.uuidString).rtf").path))
        XCTAssertEqual(PasteboardBroker.outboundDragOperationMask(for: writers), [.copy, .generic])

        await repository.close()
    }

    func testLargeFinderDropImportsEverySupportedFileAndSkipsForeignRepresentation() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let count = PasteboardBroker.maxMultiFileBundleCount + 1
        var files: [URL] = []
        for index in 0..<count {
            let url = directory.appendingPathComponent("fixture-\(index).txt")
            try Data("fixture \(index)".utf8).write(to: url)
            files.append(url)
        }
        let repository = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let store = DeskStore(repository: repository, taskEngine: TaskEngine())
        var providers = files.map { NSItemProvider(object: $0 as NSURL) }
        providers.insert(provider(.audio, data: Data([1, 2])), at: count / 2)
        let imported = await store.ingestDroppedProviders(providers)
        XCTAssertEqual(imported.count, count)
        XCTAssertEqual(imported.map(\.defaultDisplayTitle), files.map(\.lastPathComponent))
        await repository.close()
    }

    func testNativeFinderBoardKeepsOriginalFileURLAheadOfTextOrImageRepresentations() async throws {
        let dir = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("example.txt")
        let image = dir.appendingPathComponent("picture.png")
        let imageBytes = try makePNG()
        try Data("document body".utf8).write(to: file)
        try imageBytes.write(to: image)
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let documentItem = NSPasteboardItem()
        documentItem.setString("document body", forType: .string)
        documentItem.setString(file.absoluteString, forType: .fileURL)
        let rawImage = NSPasteboardItem()
        rawImage.setData(imageBytes, forType: .png)
        let fileImage = NSPasteboardItem()
        fileImage.setData(imageBytes, forType: .png)
        fileImage.setString(image.absoluteString, forType: .fileURL)
        XCTAssertTrue(board.writeObjects([documentItem, rawImage, fileImage]))
        let payloads = DeskTransferInput.snapshot(board)
        XCTAssertEqual(payloads.map(\.kind), [.file, .image, .file])
        let repository = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let store = DeskStore(repository: repository, taskEngine: TaskEngine())
        let added = await store.ingestTransferPayloads(payloads)
        XCTAssertEqual(added.map(\.kind), [.file, .image, .image])
        XCTAssertEqual(added.map(\.payloadLocation.isExternalUserFile), [true, false, true])
        XCTAssertEqual(store.items.map(\.id), added.map(\.id))
        await repository.close()
    }

    func testFolioExportCopiesEveryMemberWithoutOverwritingAndRemoveKeepsOriginals() async throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let output = directory.appendingPathComponent("export", isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let files = ["a.txt", "b.txt"].map { directory.appendingPathComponent($0) }
        for file in files { try Data(file.lastPathComponent.utf8).write(to: file) }
        let existing = output.appendingPathComponent("a.txt")
        try Data("existing".utf8).write(to: existing)
        let repository = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let engine = TaskEngine()
        let store = DeskStore(repository: repository, taskEngine: engine)
        let folio = WeaveAsset(
            kind: .file, scopes: [.deskResident], payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: files[0].path),
            contentFingerprint: "folio-export", bundledFilePaths: files.map(\.path)
        )
        _ = try await repository.upsert(folio)
        await store.reload()
        store.selection.selectSingle(folio.id)
        let submitted = await store.exportSelected(to: output)
        let job = try XCTUnwrap(submitted)
        await engine.awaitCompletion(id: job)
        let record = await engine.record(id: job)
        XCTAssertEqual(record?.state, .succeeded)
        let products = try FileManager.default.contentsOfDirectory(at: output, includingPropertiesForKeys: nil)
        let contents = try products.map { try String(contentsOf: $0, encoding: .utf8) }.sorted()
        XCTAssertEqual(contents, ["a.txt", "b.txt", "existing"])
        XCTAssertEqual(try String(contentsOf: existing, encoding: .utf8), "existing")
        await store.removeAssets(ids: [folio.id])
        for file in files { XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), file.lastPathComponent) }
        await repository.close()
    }

    func testDeskTaskVisibilityFiltersNonExportTasksAutoDismissesCompletedAndRetainsFailedUntilDismissed() async throws {
        let repository = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let engine = TaskEngine()
        let store = DeskStore(repository: repository, taskEngine: engine)
        store.completedTaskAutoDismissDuration = 0.08
        store.observeTasks()
        defer { store.stopObservingTasks() }

        // 1. Unrelated TaskEngine tasks (OCR / Flow / Toolbox) must never leak into Desk.
        let ocrID = await engine.run(TaskSubmission(kind: "capture.ocr", inputAssetIDs: [], isCancellable: true)) { _, _ in [] }
        let flowID = await engine.run(TaskSubmission(kind: "flow.preset.bundleArchiveZip", inputAssetIDs: [], isCancellable: true)) { _, _ in [] }
        await engine.awaitCompletion(id: ocrID)
        await engine.awaitCompletion(id: flowID)

        // 2. A Desk export task appears and auto-dismisses after succeeding.
        let exportID = await engine.run(TaskSubmission(kind: DeskStore.deskExportTaskKind, inputAssetIDs: [], isCancellable: true)) { _, report in
            await report(1.0)
            return []
        }
        await engine.awaitCompletion(id: exportID)

        let sawExport = await waitUntil(timeout: .seconds(1)) {
            store.tasks.contains { $0.id == exportID }
        }
        XCTAssertTrue(sawExport)
        XCTAssertEqual(store.tasks.map(\.id), [exportID], "Desk must filter out non-desk.export TaskEngine records")

        let autoDismissed = await waitUntil(timeout: .seconds(1.5)) {
            !store.visibleTaskRecords.contains { $0.id == exportID }
        }
        XCTAssertTrue(autoDismissed, "Completed desk.export row should auto-dismiss after completedTaskAutoDismissDuration")

        // 3. A failed Desk export task stays visible until explicitly dismissed.
        struct ExportFailure: LocalizedError {
            var errorDescription: String? { "Disk full" }
        }
        let failedID = await engine.run(TaskSubmission(kind: DeskStore.deskExportTaskKind, inputAssetIDs: [], isCancellable: true)) { _, _ in
            throw ExportFailure()
        }
        await engine.awaitCompletion(id: failedID)

        let sawFailure = await waitUntil(timeout: .seconds(1)) {
            store.visibleTaskRecords.contains { $0.id == failedID && $0.state == .failed }
        }
        XCTAssertTrue(sawFailure)

        try await Task.sleep(for: .milliseconds(140))
        XCTAssertTrue(
            store.visibleTaskRecords.contains { $0.id == failedID },
            "Failed desk.export task must stay visible until user dismisses it"
        )

        store.dismissTask(id: failedID)
        XCTAssertFalse(store.visibleTaskRecords.contains { $0.id == failedID })

        // 4. Re-observing after an old completed export has aged past the window does not resurface it.
        let freshStore = DeskStore(repository: repository, taskEngine: engine)
        freshStore.completedTaskAutoDismissDuration = 0.05
        freshStore.observeTasks()
        defer { freshStore.stopObservingTasks() }

        let syncedFresh = await waitUntil(timeout: .seconds(1)) {
            freshStore.tasks.contains { $0.id == failedID }
        }
        XCTAssertTrue(syncedFresh)
        XCTAssertFalse(freshStore.visibleTaskRecords.contains { $0.id == exportID })
        XCTAssertTrue(freshStore.visibleTaskRecords.contains { $0.id == failedID })

        await repository.close()
    }

    private func waitUntil(timeout: Duration, condition: @MainActor () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + timeout
        while ContinuousClock.now < deadline {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return condition()
    }

    private func provider(_ type: UTType, data: Data) -> NSItemProvider {
        let provider = NSItemProvider()
        provider.registerDataRepresentation(forTypeIdentifier: type.identifier, visibility: .all) { completion in
            completion(data, nil)
            return nil
        }
        return provider
    }

    private func makeDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func makePNG() throws -> Data {
        let image = try XCTUnwrap(CGContext(
            data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 16,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )?.makeImage())
        let data = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return data as Data
    }
}
