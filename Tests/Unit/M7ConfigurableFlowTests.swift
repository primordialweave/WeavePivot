import AppKit
import CoreGraphics
import Foundation
import PDFKit
import SwiftUI
import XCTest
@testable import WeavePluginKit
@testable import WeaveKernelCore
@testable import WeaveServices
@testable import WeaveFlowEngine
@testable import WeaveDesignSystem
@testable import WeaveArchiveConvertPlugin
@testable import WeaveClipboardPlugin
@testable import WeaveFlowPlugin

private final class CountingWorkflowOCRService: TextRecognizing, @unchecked Sendable {
    private let lock = NSLock()
    private var _callCount = 0
    private let resultText: String
    private let delaySeconds: TimeInterval

    init(resultText: String, delaySeconds: TimeInterval = 0) {
        self.resultText = resultText
        self.delaySeconds = delaySeconds
    }

    var callCount: Int {
        lock.withLock { _callCount }
    }

    private func recordInvocation() {
        lock.withLock { _callCount += 1 }
    }

    func recognizeText(in image: CGImage, languages: [String]) async throws -> String {
        recordInvocation()
        if delaySeconds > 0 {
            try await Task.sleep(nanoseconds: UInt64(delaySeconds * 1_000_000_000))
        }
        return resultText
    }
}

private final class ExportPublicationGate: @unchecked Sendable {
    private let condition = NSCondition()
    private var isReleased = false

    func wait() -> Bool {
        let deadline = Date().addingTimeInterval(5)
        condition.lock()
        defer { condition.unlock() }
        while !isReleased {
            if !condition.wait(until: deadline) { return isReleased }
        }
        return true
    }

    func release() {
        condition.lock()
        isReleased = true
        condition.broadcast()
        condition.unlock()
    }
}

private actor WorkflowIntentExecutionGate {
    private var hasEntered = false
    private var isReleased = false
    private var enteredWaiter: CheckedContinuation<Void, Never>?
    private var releaseWaiters: [CheckedContinuation<Void, Never>] = []

    func suspend() async {
        await withCheckedContinuation { continuation in
            hasEntered = true
            enteredWaiter?.resume()
            enteredWaiter = nil
            if isReleased {
                continuation.resume()
            } else {
                releaseWaiters.append(continuation)
            }
        }
    }

    func waitUntilEntered() async {
        guard !hasEntered else { return }
        await withCheckedContinuation { enteredWaiter = $0 }
    }

    func release() {
        isReleased = true
        let waiters = releaseWaiters
        releaseWaiters.removeAll()
        waiters.forEach { $0.resume() }
    }
}

final class M7ConfigurableFlowTests: XCTestCase {
    private func makeTempDirectory() throws -> URL {
        let base = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("weavepivot-m7-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(
            at: base,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        return base
    }

    private func makeTestImageData(width: Int = 120, height: Int = 80) throws -> Data {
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
        ctx.setFillColor(CGColor(red: 0.30, green: 0.72, blue: 0.61, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = ctx.makeImage()!
        return try SystemScreenCaptureBroker.encodePNG(from: image)
    }

    func testWorkflowStepEditingAndStaticChainValidation() {
        var workflow = SerialWorkflowDefinition(
            name: "Chain Test",
            steps: [
                WorkflowStepTemplate.ocrExtract.makeDefaultStep(),
                WorkflowStepTemplate.convertImage.makeDefaultStep()
            ]
        )

        let invalidChain = WorkflowValidator.validate(workflow)
        XCTAssertTrue(invalidChain.contains {
            if case .incompatibleStepChain = $0 { return true }
            return false
        })

        // Reorder convertImage before ocrExtract -> image -> convertImage -> ocrExtract is valid!
        XCTAssertTrue(workflow.moveStepUp(id: workflow.steps[1].id))
        workflow.appendStep(WorkflowStepTemplate.cleanText.makeDefaultStep())
        workflow.appendStep(WorkflowStepTemplate.renamePattern.makeDefaultStep())
        workflow.appendStep(WorkflowStepTemplate.bundleZip.makeDefaultStep())
        XCTAssertTrue(WorkflowValidator.validate(workflow).isEmpty)

        // Unsafe rename template, empty name, and out-of-range timeout are caught statically.
        var bad = workflow
        bad.name = "   "
        bad.steps[0].timeoutSeconds = 999
        let renameID = bad.steps[3].id
        bad.updateStep(WorkflowStep(id: renameID, timeoutSeconds: 15, kind: .renamePattern(template: "../escape")))
        let issues = WorkflowValidator.validate(bad)
        XCTAssertTrue(issues.contains(.invalidWorkflowName))
        XCTAssertTrue(issues.contains {
            if case .invalidTimeout = $0 { return true }
            return false
        })
        XCTAssertTrue(issues.contains {
            if case .unsafeFilenameTemplate = $0 { return true }
            return false
        })
    }

    func testExclusiveExportsKeepLateCollisionAndBothStagedPayloads() async throws {
        enum FixtureError: Error { case stagingBarrierTimedOut }
        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let alreadyThere = directory.appendingPathComponent("report.txt")
        let original = Data("existing output from another process".utf8)
        let first = Data(repeating: 0x41, count: 256 * 1024)
        let second = Data(repeating: 0x42, count: 256 * 1024)
        let staged = expectation(description: "Both payloads were staged before either publication")
        staged.expectedFulfillmentCount = 2
        let publish = ExportPublicationGate()
        let worker = DispatchQueue(label: "WeavePivotTests.ExclusiveExport", qos: .userInitiated, attributes: .concurrent)

        @Sendable func export(_ data: Data) async throws -> URL {
            try await withCheckedThrowingContinuation { continuation in
                worker.async {
                    continuation.resume(with: Result {
                        try NonOverwritingExport.publish(
                            in: directory, stem: "report", fileExtension: "txt", suffixSeparator: "-"
                        ) { stagedURL in
                            try data.write(to: stagedURL)
                            staged.fulfill()
                            guard publish.wait() else {
                                throw FixtureError.stagingBarrierTimedOut
                            }
                        }
                    })
                }
            }
        }

        async let firstURL = export(first)
        async let secondURL = export(second)
        await fulfillment(of: [staged], timeout: 3)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), [])
        try original.write(to: alreadyThere)
        publish.release()
        let (firstResult, secondResult) = try await (firstURL, secondURL)

        XCTAssertEqual(Set([firstResult.lastPathComponent, secondResult.lastPathComponent]), ["report-2.txt", "report-3.txt"])
        XCTAssertEqual(try Data(contentsOf: firstResult), first)
        XCTAssertEqual(try Data(contentsOf: secondResult), second)
        XCTAssertEqual(try Data(contentsOf: alreadyThere), original)
        XCTAssertEqual(Set(try FileManager.default.contentsOfDirectory(atPath: directory.path)), ["report.txt", "report-2.txt", "report-3.txt"])
    }

    @MainActor
    func testCustomSerialWorkflowEndToEndWithRenameAndNonDestructiveExport() async throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let exportDir = dir.appendingPathComponent("Export", isDirectory: true)
        try FileManager.default.createDirectory(at: exportDir, withIntermediateDirectories: true)
        let preExistingURL = exportDir.appendingPathComponent("doc_01.txt")
        try Data("USER ORIGINAL FILE".utf8).write(to: preExistingURL)

        let blobs = try ManagedBlobStore(mode: .memoryOnly)
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobs)
        let engine = TaskEngine()
        let workflowsURL = dir.appendingPathComponent("workflows.json")
        let store = WorkflowPersistenceStore(mode: .persistent(fileURL: workflowsURL))
        let ocrStub = CountingWorkflowOCRService(resultText: "织枢工作流第一行\n继续同一段落\n\nSecond\u{0020}\nLine")

        let imgID = UUID()
        let imgData = try makeTestImageData()
        let digest = try await repo.storeManagedBlob(id: imgID, data: imgData, fileExtension: "png")
        let inputAsset = try await repo.upsert(WeaveAsset(
            kind: .image,
            scopes: [.deskResident],
            payloadLocation: .managedBlob(blobID: imgID, fileExtension: "png"),
            contentFingerprint: "m7-img:\(digest)",
            byteCount: Int64(imgData.count)
        ))

        var copied: [String] = []
        let orchestrator = WorkflowOrchestrator(
            repository: repo,
            store: store,
            taskEngine: engine,
            ocrService: ocrStub,
            onWritePasteboardText: { text in copied.append(text) }
        )

        let customWorkflow = SerialWorkflowDefinition(
            name: "JPEG OCR Export",
            steps: [
                WorkflowStep(kind: .convertImage(format: .jpeg, compressionQuality: 0.85, maxPixelDimension: 80, stripMetadata: true)),
                WorkflowStep(kind: .ocrExtract(languages: [.zhHans, .enUS], cleanLineWraps: true)),
                WorkflowStep(kind: .cleanText(mergeLineWraps: true, trimWhitespace: true, collapseBlankLines: true)),
                WorkflowStep(kind: .renamePattern(template: "doc_{index}")),
                WorkflowStep(kind: .deliverOutput(copyTextToPasteboard: true, saveToDesk: true, exportDirectoryPath: exportDir.path))
            ]
        )
        orchestrator.saveWorkflow(customWorkflow)
        orchestrator.selectedWorkflowID = customWorkflow.id

        let produced = await orchestrator.runSelectedWorkflow(explicitAssetIDs: [inputAsset.id])
        XCTAssertEqual(produced.count, 1)
        XCTAssertEqual(copied.count, 1)
        XCTAssertTrue(copied[0].contains("织枢工作流第一行继续同一段落"))

        // Collision-safe export must NOT overwrite existing doc_01.txt
        let originalPreserved = try String(contentsOf: preExistingURL, encoding: .utf8)
        XCTAssertEqual(originalPreserved, "USER ORIGINAL FILE")
        let exportedUnique = exportDir.appendingPathComponent("doc_01-2.txt")
        XCTAssertTrue(FileManager.default.fileExists(atPath: exportedUnique.path))

        // Persistence roundtrip and POSIX 0600 check
        let attrs = try FileManager.default.attributesOfItem(atPath: workflowsURL.path)
        XCTAssertEqual((attrs[.posixPermissions] as? NSNumber)?.intValue, 0o600)
        let reloaded = WorkflowPersistenceStore(mode: .persistent(fileURL: workflowsURL))
        XCTAssertTrue(reloaded.current.workflows.contains { $0.id == customWorkflow.id })
        XCTAssertEqual(reloaded.current.runHistory.first?.state, .succeeded)
    }

    @MainActor
    func testDiscardFailedWorkflowKeepsEarlierManagedOutputAndDefersNewOutputs() async throws {
        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let blobs = try ManagedBlobStore(mode: .memoryOnly)
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobs)
        let orchestrator = WorkflowOrchestrator(
            repository: repo, store: WorkflowPersistenceStore(mode: .ephemeral), taskEngine: TaskEngine()
        )
        let data = try makeTestImageData()
        let inputBlob = UUID()
        let digest = try await repo.storeManagedBlob(id: inputBlob, data: data, fileExtension: "png")
        let input = try await repo.upsert(WeaveAsset(
            kind: .image, scopes: [.deskResident],
            payloadLocation: .managedBlob(blobID: inputBlob, fileExtension: "png"),
            contentFingerprint: "workflow-regression-input:\(digest)",
            byteCount: Int64(data.count)
        ))
        let save = WorkflowStep(kind: .deliverOutput(copyTextToPasteboard: false, saveToDesk: true, exportDirectoryPath: nil))
        let success = SerialWorkflowDefinition(
            name: "Successful delivery", steps: [save], failurePolicy: .abortAndDiscardIntermediate
        )
        orchestrator.saveWorkflow(success)
        let outputs = await orchestrator.runWorkflow(id: success.id, explicitAssetIDs: [input.id])
        XCTAssertEqual(orchestrator.runHistory.first?.state, .succeeded)
        let earlier = try XCTUnwrap(outputs.first)
        _ = try await repo.setPinned(id: earlier.id, pinned: true)

        let failure = SerialWorkflowDefinition(
            name: "Failure after repeated and new deliveries",
            steps: [
                save,
                WorkflowStep(kind: .bundleZip(archiveBaseName: "synthetic")),
                WorkflowStep(kind: save.kind),
                WorkflowStep(kind: .deliverOutput(
                    copyTextToPasteboard: false, saveToDesk: false,
                    exportDirectoryPath: directory.appendingPathComponent("missing").path
                ))
            ],
            failurePolicy: .abortAndDiscardIntermediate
        )
        orchestrator.saveWorkflow(failure)
        let failedOutputs = await orchestrator.runWorkflow(id: failure.id, explicitAssetIDs: [input.id])
        XCTAssertTrue(failedOutputs.isEmpty)
        XCTAssertEqual(orchestrator.runHistory.first?.state, .failed)
        XCTAssertEqual(orchestrator.runHistory.first?.failedStepIndex, 3)
        let surviving = try await repo.query(AssetQuery(scope: .deskResident))
        XCTAssertEqual(Set(surviving.map(\.id)), [input.id, earlier.id])
        XCTAssertEqual(surviving.first(where: { $0.id == earlier.id })?.isPinned, true)
        let survivingData = try await AssetPayloadReader.readData(for: earlier, repository: repo).data
        XCTAssertEqual(survivingData, data)
        let managedBytes = try await blobs.totalManagedBytes()
        XCTAssertEqual(managedBytes, Int64(data.count * 2))
    }

    func testWorkflowAssetBatchRemovesStagingAfterSecondPayloadFails() async throws {
        let blobs = try ManagedBlobStore(mode: .memoryOnly, maxPayloadBytes: 16)
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobs)
        let drafts = [Data(repeating: 0x2a, count: 8), Data(repeating: 0x2b, count: 17)].enumerated().map { index, bytes in
            let asset = WeaveAsset(
                kind: .file, scopes: [.deskResident],
                payloadLocation: .managedBlob(blobID: UUID(), fileExtension: "bin"),
                contentFingerprint: "workflow-staging-test-\(index)",
                byteCount: Int64(bytes.count)
            )
            return SQLiteAssetRepository.ManagedAssetDraft(asset: asset, title: "Fixture", searchText: "fixture", blobData: bytes)
        }
        do {
            _ = try await repo.publishManagedAssets(drafts)
            XCTFail("Expected the repository to reject the oversized draft")
        } catch ManagedBlobStoreError.sizeLimitExceeded {
            let stored = try await repo.query(AssetQuery(scope: .deskResident))
            let managedBytes = try await blobs.totalManagedBytes()
            XCTAssertTrue(stored.isEmpty)
            XCTAssertEqual(managedBytes, 0)
        }
    }

    @MainActor
    func testSelectedWorkflowInputsDoNotExpandAndResolveBeyondRecentLimit() async throws {
        let blobs = try ManagedBlobStore(mode: .memoryOnly)
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobs)
        let old = try await repo.upsert(WeaveAsset(
            kind: .text, scopes: [.deskResident], payloadLocation: .inlineText("old selected"),
            contentFingerprint: "test-old-selection", updatedAt: Date(timeIntervalSince1970: 1)
        ))
        for index in 0...500 {
            _ = try await repo.upsert(WeaveAsset(
                kind: .text, scopes: [.deskResident], payloadLocation: .inlineText("new \(index)"),
                contentFingerprint: "test-unrelated-\(index)"
            ))
        }
        let chosen = try await AssetPayloadReader.workflowInputs(
            selection: [old.id], kind: .text, limit: 500, desk: repo, clipboard: nil
        )
        XCTAssertEqual(chosen.map(\.asset.id), [old.id])

        let missingID = UUID()
        let orchestrator = WorkflowOrchestrator(
            repository: repo, store: WorkflowPersistenceStore(mode: .ephemeral), taskEngine: TaskEngine()
        )
        let flow = SerialWorkflowDefinition(
            name: "Only selected input",
            steps: [WorkflowStep(kind: .deliverOutput(copyTextToPasteboard: false, saveToDesk: true, exportDirectoryPath: nil))]
        )
        orchestrator.saveWorkflow(flow)
        orchestrator.stageAssets([missingID])
        let failed = await orchestrator.runWorkflow(id: flow.id)
        XCTAssertTrue(failed.isEmpty)
        XCTAssertEqual(orchestrator.runHistory.first?.state, .failed)
        XCTAssertEqual(orchestrator.runHistory.first?.inputAssetIDs, [missingID])
        let currentAssets = try await repo.summaryCounts(scope: .deskResident)
        XCTAssertEqual(currentAssets.totalCount, 502)
    }

    @MainActor
    func testExplicitSessionClipboardWorkflowWritesOnlyDeskOutputToDurableNamespace() async throws {
        let directory = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let deskBlobs = try ManagedBlobStore(mode: .persistent(rootURL: directory.appendingPathComponent("blobs")))
        let desk = try SQLiteAssetRepository(mode: .persistent(databaseURL: directory.appendingPathComponent("desk.sqlite")), blobStore: deskBlobs)
        let clipboardBlobs = try ManagedBlobStore(mode: .memoryOnly)
        let clipboard = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: clipboardBlobs)
        let png = try makeTestImageData()
        let blobID = UUID()
        let digest = try await clipboard.storeManagedBlob(id: blobID, data: png, fileExtension: "png")
        let input = try await clipboard.upsert(WeaveAsset(
            kind: .image, scopes: [.clipboardHistory], payloadLocation: .managedBlob(blobID: blobID, fileExtension: "png"),
            contentFingerprint: "session-input-\(digest)", byteCount: Int64(png.count)
        ))
        let flow = WorkflowOrchestrator(
            repository: desk, store: WorkflowPersistenceStore(mode: .ephemeral), taskEngine: TaskEngine()
        )
        flow.clipboardInputRepository = { clipboard }
        let definition = SerialWorkflowDefinition(
            name: "Explicitly deliver session clipboard input",
            steps: [WorkflowStep(kind: .deliverOutput(copyTextToPasteboard: false, saveToDesk: true, exportDirectoryPath: nil))]
        )
        flow.saveWorkflow(definition)
        let result = await flow.runWorkflow(id: definition.id, explicitAssetIDs: [input.id])
        let output = try XCTUnwrap(result.first)
        let outputBytes = try await AssetPayloadReader.readData(for: output, repository: desk).data
        XCTAssertEqual(outputBytes, png)
        XCTAssertEqual(output.scopes, [.deskResident])
        let persistedHistory = try await desk.query(AssetQuery(scope: .clipboardHistory))
        XCTAssertTrue(persistedHistory.isEmpty)
    }

    @MainActor
    func testWorkflowPreservesChosenNamespaceAcrossRetryAndRejectsAmbiguousLegacyID() async throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let desk = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let clip = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let id = UUID()
        _ = try await desk.upsert(WeaveAsset(id: id, kind: .text, scopes: [.deskResident],
            payloadLocation: .inlineText("older Desk value"), contentFingerprint: "wp-source-desk"))
        _ = try await clip.upsert(WeaveAsset(id: id, kind: .text, scopes: [.clipboardHistory],
            payloadLocation: .inlineText("edited clipboard value"), contentFingerprint: "wp-source-clipboard"))
        let ambiguous = try await AssetPayloadReader.workflowInputs(
            selection: [id], kind: .text, limit: 500, desk: desk, clipboard: clip
        )
        XCTAssertTrue(ambiguous.isEmpty)

        let workflowURL = dir.appendingPathComponent("workflows.json")
        let output = dir.appendingPathComponent("export")
        let definition = SerialWorkflowDefinition(name: "Scoped retry", steps: [WorkflowStep(kind: .deliverOutput(
            copyTextToPasteboard: true, saveToDesk: false, exportDirectoryPath: output.path
        ))], failurePolicy: .abortAndDiscardIntermediate)
        let first = WorkflowOrchestrator(repository: desk, store: WorkflowPersistenceStore(mode: .persistent(fileURL: workflowURL)), taskEngine: TaskEngine())
        first.clipboardInputRepository = { clip }
        first.saveWorkflow(definition)
        first.stageAssets([id], from: .clipboardHistory)
        _ = await first.runWorkflow(id: definition.id)
        let failed = try XCTUnwrap(first.runHistory.first)
        XCTAssertEqual(failed.state, .failed)

        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        var copied: [String] = []
        let reopened = WorkflowOrchestrator(repository: desk, store: WorkflowPersistenceStore(mode: .persistent(fileURL: workflowURL)),
            taskEngine: TaskEngine(), onWritePasteboardText: { copied.append($0) })
        reopened.clipboardInputRepository = { clip }
        _ = await reopened.retryRun(runID: failed.id)
        XCTAssertEqual(reopened.runHistory.first?.state, .succeeded)
        XCTAssertEqual(copied, ["edited clipboard value"])
        let exports = try FileManager.default.contentsOfDirectory(at: output, includingPropertiesForKeys: nil)
        XCTAssertEqual(try String(contentsOf: XCTUnwrap(exports.first), encoding: .utf8), "edited clipboard value")

        _ = try await clip.remove(ids: [id], from: .clipboardHistory)
        _ = await reopened.retryRun(runID: failed.id)
        XCTAssertEqual(reopened.runHistory.first?.state, .failed)
        XCTAssertEqual(copied.count, 1)
    }

    @MainActor
    func testCheckpointRetryResumesFromFailedStepAndStepTimeout() async throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let missingExportDir = dir.appendingPathComponent("MissingSubfolder/DelayedFolder", isDirectory: true)
        let blobs = try ManagedBlobStore(mode: .memoryOnly)
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobs)
        let engine = TaskEngine()
        let store = WorkflowPersistenceStore(mode: .ephemeral)
        let ocrStub = CountingWorkflowOCRService(resultText: "Checkpoint Test Line")

        let imgID = UUID()
        let imgData = try makeTestImageData()
        let digest = try await repo.storeManagedBlob(id: imgID, data: imgData, fileExtension: "png")
        let inputAsset = try await repo.upsert(WeaveAsset(
            kind: .image,
            scopes: [.deskResident],
            payloadLocation: .managedBlob(blobID: imgID, fileExtension: "png"),
            contentFingerprint: "m7-retry:\(digest)",
            byteCount: Int64(imgData.count)
        ))

        let orchestrator = WorkflowOrchestrator(
            repository: repo,
            store: store,
            taskEngine: engine,
            ocrService: ocrStub
        )

        let workflow = SerialWorkflowDefinition(
            name: "Checkpoint Retry Flow",
            steps: [
                WorkflowStep(timeoutSeconds: 10, kind: .ocrExtract(languages: [.enUS], cleanLineWraps: true)),
                WorkflowStep(timeoutSeconds: 10, kind: .cleanText(mergeLineWraps: true, trimWhitespace: true, collapseBlankLines: true)),
                WorkflowStep(timeoutSeconds: 10, kind: .deliverOutput(copyTextToPasteboard: false, saveToDesk: true, exportDirectoryPath: missingExportDir.path))
            ],
            failurePolicy: .stopAndKeepCompleted
        )
        orchestrator.saveWorkflow(workflow)

        // Run 1 fails at step index 2 because missingExportDir does not exist yet.
        let run1Outputs = await orchestrator.runWorkflow(id: workflow.id, explicitAssetIDs: [inputAsset.id])
        XCTAssertTrue(run1Outputs.isEmpty)
        XCTAssertEqual(ocrStub.callCount, 1)
        let failedRecord = try XCTUnwrap(orchestrator.runHistory.first)
        XCTAssertEqual(failedRecord.state, .failed)
        XCTAssertEqual(failedRecord.failedStepIndex, 2)
        XCTAssertEqual(failedRecord.stepRecords.map(\.state), [.succeeded, .succeeded, .failed])

        // Now create the missing directory and retry: upstream OCR step must NOT run a second time.
        try FileManager.default.createDirectory(at: missingExportDir, withIntermediateDirectories: true)
        let retryOutputs = await orchestrator.retryRun(runID: failedRecord.id)
        XCTAssertEqual(retryOutputs.count, 1)
        XCTAssertEqual(ocrStub.callCount, 1, "Checkpointed retry should skip already-succeeded OCR step 0")
        let retryRecord = try XCTUnwrap(orchestrator.runHistory.first)
        XCTAssertEqual(retryRecord.state, .succeeded)
        XCTAssertEqual(retryRecord.stepRecords.map(\.state), [.succeeded, .succeeded, .succeeded])

        // Step timeout check (1.0s step timeout vs 2.5s slow recognizer).
        let slowOCR = CountingWorkflowOCRService(resultText: "Late", delaySeconds: 2.5)
        let timeoutOrchestrator = WorkflowOrchestrator(
            repository: repo,
            store: WorkflowPersistenceStore(mode: .ephemeral),
            taskEngine: engine,
            ocrService: slowOCR
        )
        let slowWorkflow = SerialWorkflowDefinition(
            name: "Slow Timeout",
            steps: [
                WorkflowStep(timeoutSeconds: 1.0, kind: .ocrExtract(languages: [.enUS], cleanLineWraps: true))
            ]
        )
        timeoutOrchestrator.saveWorkflow(slowWorkflow)
        let timedOutOutputs = await timeoutOrchestrator.runWorkflow(id: slowWorkflow.id, explicitAssetIDs: [inputAsset.id])
        XCTAssertTrue(timedOutOutputs.isEmpty)
        XCTAssertEqual(timeoutOrchestrator.runHistory.first?.state, .failed)
        XCTAssertEqual(timeoutOrchestrator.runHistory.first?.failedStepIndex, 0)
    }

    func testAutoRuleSuggestorAndSettingsBackwardCompatibility() throws {
        let img1 = WeaveAsset(kind: .image, scopes: [.deskResident], payloadLocation: .inlineText("a"), contentFingerprint: "a")
        let img2 = WeaveAsset(kind: .image, scopes: [.deskResident], payloadLocation: .inlineText("b"), contentFingerprint: "b")
        let txt1 = WeaveAsset(kind: .text, scopes: [.deskResident], payloadLocation: .inlineText("c"), contentFingerprint: "c")

        XCTAssertEqual(FlowRuleSuggestor.evaluate(newlyIngestedAssets: [img1], enabled: true)?.targetPreset, .captureExtractClean)
        XCTAssertEqual(FlowRuleSuggestor.evaluate(newlyIngestedAssets: [img1, img2], enabled: true)?.targetPreset, .batchConvertImages)
        XCTAssertEqual(FlowRuleSuggestor.evaluate(newlyIngestedAssets: [img1, txt1, txt1], enabled: true)?.targetPreset, .bundleArchiveZip)
        XCTAssertNil(FlowRuleSuggestor.evaluate(newlyIngestedAssets: [img1, img2], enabled: false))

        // Backward compatibility: legacy PersistedPreferences without deskAutoRuleSuggestionsEnabled decodes as true.
        let sample = PersistedPreferences(language: .zhHans, userSettings: .defaults, activeProfile: .coding)
        let encoded = try JSONEncoder().encode(sample)
        var root = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        var settingsObj = try XCTUnwrap(root["userSettings"] as? [String: Any])
        settingsObj.removeValue(forKey: "deskAutoRuleSuggestionsEnabled")
        root["userSettings"] = settingsObj
        let legacyData = try JSONSerialization.data(withJSONObject: root)

        let decoded = try JSONDecoder().decode(PersistedPreferences.self, from: legacyData)
        XCTAssertTrue(decoded.userSettings.deskAutoRuleSuggestionsEnabled)
        XCTAssertEqual(decoded.activeProfile, .coding)
    }

    @MainActor
    func testAbortAndDiscardIntermediateDefersFilesystemExportAndPreventsConcurrentRuns() async throws {
        let exportDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("weavepivot-flow-export-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: exportDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: exportDir) }

        let blobs = try ManagedBlobStore(mode: .memoryOnly)
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobs)
        let slowOCR = CountingWorkflowOCRService(resultText: "Deferred export", delaySeconds: 0.35)
        let orchestrator = WorkflowOrchestrator(
            repository: repo,
            store: WorkflowPersistenceStore(mode: .ephemeral),
            taskEngine: TaskEngine(),
            ocrService: slowOCR
        )

        let data = try makeTestImageData()
        let blobID = UUID()
        _ = try await repo.storeManagedBlob(id: blobID, data: data, fileExtension: "png")
        let input = try await repo.upsert(
            WeaveAsset(
                kind: .image,
                scopes: [.deskResident],
                payloadLocation: .managedBlob(blobID: blobID, fileExtension: "png"),
                contentFingerprint: "flow-deferred-export-input",
                byteCount: Int64(data.count)
            )
        )

        // 1. Failing later step under .abortAndDiscardIntermediate must not leave exported files on disk.
        let missingDir = exportDir.appendingPathComponent("does-not-exist", isDirectory: true)
        let failingFlow = SerialWorkflowDefinition(
            name: "Deferred Export Failure",
            steps: [
                WorkflowStep(kind: .deliverOutput(
                    copyTextToPasteboard: false,
                    saveToDesk: false,
                    exportDirectoryPath: exportDir.path
                )),
                WorkflowStep(kind: .deliverOutput(
                    copyTextToPasteboard: false,
                    saveToDesk: false,
                    exportDirectoryPath: missingDir.path
                ))
            ],
            failurePolicy: .abortAndDiscardIntermediate
        )
        orchestrator.saveWorkflow(failingFlow)
        let failedOutputs = await orchestrator.runWorkflow(id: failingFlow.id, explicitAssetIDs: [input.id])
        XCTAssertTrue(failedOutputs.isEmpty)
        XCTAssertEqual(orchestrator.runHistory.first?.state, .failed)
        let exportedAfterFailure = try FileManager.default.contentsOfDirectory(atPath: exportDir.path)
        XCTAssertTrue(exportedAfterFailure.isEmpty)

        // 2. Concurrent run invocation while a run is active must be rejected without clobbering activeRun.
        let slowFlow = SerialWorkflowDefinition(
            name: "Slow Serial Flow",
            steps: [
                WorkflowStep(timeoutSeconds: 5.0, kind: .ocrExtract(languages: [.enUS], cleanLineWraps: true)),
                WorkflowStep(kind: .deliverOutput(copyTextToPasteboard: false, saveToDesk: true, exportDirectoryPath: exportDir.path))
            ],
            failurePolicy: .abortAndDiscardIntermediate
        )
        orchestrator.saveWorkflow(slowFlow)

        let firstTask = Task { @MainActor in
            await orchestrator.runWorkflow(id: slowFlow.id, explicitAssetIDs: [input.id])
        }
        try await Task.sleep(for: .milliseconds(60))
        let secondOutputs = await orchestrator.runWorkflow(id: slowFlow.id, explicitAssetIDs: [input.id])
        XCTAssertTrue(secondOutputs.isEmpty)
        let firstOutputs = await firstTask.value
        XCTAssertEqual(firstOutputs.count, 1)
        let exportedAfterSuccess = try FileManager.default.contentsOfDirectory(atPath: exportDir.path)
        XCTAssertEqual(exportedAfterSuccess.count, 1)
    }

    // MARK: - Phase 1 Flow Refactoring Coverage (`ADR-023`, `FLOW-P1-01`..`FLOW-P1-10`)

    func testPhase1UTTypeChainValidationDetectsIncompatiblePluginStepChain() {
        let textStep = RegisteredPluginFlowStep(
            pluginID: ArchiveConvertPlugin.pluginID,
            descriptor: FlowStepDescriptor(
                id: "toolbox.jsonFormat",
                titleKey: "plugin.toolbox.flow.jsonFormat",
                inputTypeIdentifiers: ["public.utf8-plain-text"],
                outputTypeIdentifiers: ["public.utf8-plain-text"]
            )
        )
        let imageStep = RegisteredPluginFlowStep(
            pluginID: ArchiveConvertPlugin.pluginID,
            descriptor: FlowStepDescriptor(
                id: "toolbox.exifScrub",
                titleKey: "plugin.toolbox.flow.exifScrub",
                inputTypeIdentifiers: ["public.image"],
                outputTypeIdentifiers: ["public.image"]
            )
        )
        let catalog = [textStep, imageStep]

        // Incompatible chain: JSON format (text) -> EXIF scrub (image)
        let invalidFlow = SerialWorkflowDefinition(
            name: "Bad Text-to-Image Chain",
            steps: [
                WorkflowStep(kind: .pluginStep(pluginID: ArchiveConvertPlugin.pluginID, stepID: "toolbox.jsonFormat", title: "JSON", parameters: [:])),
                WorkflowStep(kind: .pluginStep(pluginID: ArchiveConvertPlugin.pluginID, stepID: "toolbox.exifScrub", title: "EXIF", parameters: [:]))
            ]
        )
        let invalidIssues = WorkflowValidator.validate(invalidFlow, pluginSteps: catalog)
        XCTAssertTrue(invalidIssues.contains {
            if case .incompatibleStepChain(_, let idx, _) = $0 { return idx == 1 }
            return false
        })

        // Compatible chain: JSON format (text) -> Clean text (text)
        let validFlow = SerialWorkflowDefinition(
            name: "Good Text Chain",
            steps: [
                WorkflowStep(kind: .pluginStep(pluginID: ArchiveConvertPlugin.pluginID, stepID: "toolbox.jsonFormat", title: "JSON", parameters: [:])),
                WorkflowStep(kind: .cleanText(mergeLineWraps: true, trimWhitespace: true, collapseBlankLines: true))
            ]
        )
        XCTAssertTrue(WorkflowValidator.validate(validFlow, pluginSteps: catalog).isEmpty)
    }

    @MainActor
    func testPhase1ExplicitInputRefusesSilentDeskSweepAndRunsOnDroppedFilesAndInlineText() async throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let blobs = try ManagedBlobStore(mode: .memoryOnly)
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobs)
        for idx in 0..<5 {
            _ = try await repo.upsert(WeaveAsset(
                kind: .text,
                scopes: [.deskResident],
                payloadLocation: .inlineText("Desk item \(idx)"),
                contentFingerprint: "explicit-desk-\(idx)"
            ))
        }

        var copiedTexts: [String] = []
        let orchestrator = WorkflowOrchestrator(
            repository: repo,
            store: WorkflowPersistenceStore(mode: .ephemeral),
            taskEngine: TaskEngine(),
            onWritePasteboardText: { copiedTexts.append($0) }
        )

        let flow = SerialWorkflowDefinition(
            name: "Explicit Clean Copy",
            steps: [
                WorkflowStep(kind: .cleanText(mergeLineWraps: true, trimWhitespace: true, collapseBlankLines: true)),
                WorkflowStep(kind: .deliverOutput(copyTextToPasteboard: true, saveToDesk: true, exportDirectoryPath: nil))
            ],
            inputSourceMode: .explicitOrSelected
        )
        orchestrator.saveWorkflow(flow)

        // 1. Running with zero staged inputs MUST NOT silently sweep Desk items.
        let swept = await orchestrator.runWorkflow(id: flow.id)
        XCTAssertTrue(swept.isEmpty)
        XCTAssertEqual(orchestrator.runHistory.first?.state, .failed)
        XCTAssertTrue(copiedTexts.isEmpty)

        // 2. Explicit inline text stages and produces live output preview.
        let rawInline = "Hello\n\n\n   WeaveFlow   "
        let expectedCleaned = OCRTextCleaner.clean(
            rawInline,
            mergeLineWraps: true,
            trimWhitespace: true,
            collapseBlankLines: true
        )
        orchestrator.stageInlineText(rawInline)
        let inlineOutputs = await orchestrator.runWorkflow(id: flow.id)
        XCTAssertEqual(inlineOutputs.count, 1)
        XCTAssertEqual(orchestrator.runHistory.first?.state, .succeeded)
        XCTAssertEqual(copiedTexts.last, expectedCleaned)
        XCTAssertEqual(orchestrator.lastRunOutputs.count, 1)
        XCTAssertEqual(orchestrator.lastRunOutputs.first?.fullText, expectedCleaned)

        // 3. Mist Shield clears sensitive session previews immediately.
        orchestrator.clearSensitiveSessionPreviews()
        XCTAssertTrue(orchestrator.lastRunOutputs.isEmpty)
        XCTAssertNil(orchestrator.stagedInlineText)

        // 4. Dropped external file runs non-destructively (original untouched on disk).
        let sourceFile = dir.appendingPathComponent("notes.txt")
        let originalContent = "Line A   \n\n\nLine B  "
        try originalContent.write(to: sourceFile, atomically: true, encoding: .utf8)
        orchestrator.stageFileURLs([sourceFile])
        let fileOutputs = await orchestrator.runWorkflow(id: flow.id)
        XCTAssertEqual(fileOutputs.count, 1)
        XCTAssertEqual(orchestrator.runHistory.first?.state, .succeeded)
        XCTAssertEqual(try String(contentsOf: sourceFile, encoding: .utf8), originalContent)
    }

    @MainActor
    func testWorkflowIntentExecutionReturnsRequestLocalResultAndPreservesOtherStagedInput() async throws {
        let blobs = try ManagedBlobStore(mode: .memoryOnly)
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobs)
        let orchestrator = WorkflowOrchestrator(
            repository: repo,
            store: WorkflowPersistenceStore(mode: .ephemeral),
            taskEngine: TaskEngine()
        )
        let gate = WorkflowIntentExecutionGate()
        let pluginID = "test.workflow-intent"
        let stepID = "hold"
        let descriptor = FlowStepDescriptor(
            id: stepID,
            titleKey: "test.workflowIntent.hold",
            inputTypeIdentifiers: ["public.utf8-plain-text"],
            outputTypeIdentifiers: ["public.utf8-plain-text"]
        )
        orchestrator.availablePluginSteps = [RegisteredPluginFlowStep(pluginID: pluginID, descriptor: descriptor)]
        orchestrator.pluginStepExecutor = { _, _, inputs, _ in inputs }
        let workflow = SerialWorkflowDefinition(
            name: "Request Local Intent",
            steps: [WorkflowStep(kind: .pluginStep(pluginID: pluginID, stepID: stepID, title: "Hold", parameters: [:]))],
            inputSourceMode: .explicitOrSelected
        )
        orchestrator.saveWorkflow(workflow)
        let previousResult = await orchestrator.runWorkflowRequest(id: workflow.id, inlineText: "previous completed run")
        let previousRecordID = try XCTUnwrap(previousResult.record?.id)

        orchestrator.pluginStepExecutor = { _, _, inputs, _ in
            await gate.suspend()
            return inputs
        }
        orchestrator.stageInlineText("Input staged by Flow Studio")

        let firstRun = Task { @MainActor in
            await orchestrator.runWorkflowRequest(id: workflow.id, inlineText: "first request")
        }
        await gate.waitUntilEntered()

        let overlappingRun = await orchestrator.runWorkflowRequest(id: workflow.id, inlineText: "second request")
        XCTAssertEqual(overlappingRun.status, .alreadyRunning)
        XCTAssertNil(overlappingRun.record)
        XCTAssertEqual(orchestrator.runHistory.first?.id, previousRecordID)
        XCTAssertEqual(orchestrator.stagedInlineText, "Input staged by Flow Studio")

        await gate.release()
        let firstResult = await firstRun.value
        XCTAssertEqual(firstResult.status, .finished)
        XCTAssertEqual(firstResult.record?.state, .succeeded)
        XCTAssertEqual(firstResult.outputs.first?.fullText, "first request")
        XCTAssertEqual(orchestrator.stagedInlineText, "Input staged by Flow Studio")
    }

    @MainActor
    func testPhase1FilterItemsPerItemErrorIsolationAndUndoRedo() async throws {
        let blobs = try ManagedBlobStore(mode: .memoryOnly)
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobs)

        let goodText = try await repo.upsert(WeaveAsset(
            kind: .text,
            scopes: [.deskResident],
            payloadLocation: .inlineText("{\"b\":2,\"a\":1}"),
            contentFingerprint: "phase1-good-json",
            customAlias: "report-good"
        ))
        let badText = try await repo.upsert(WeaveAsset(
            kind: .text,
            scopes: [.deskResident],
            payloadLocation: .inlineText("{not valid json"),
            contentFingerprint: "phase1-bad-json",
            customAlias: "report-bad"
        ))
        let skippedByName = try await repo.upsert(WeaveAsset(
            kind: .text,
            scopes: [.deskResident],
            payloadLocation: .inlineText("{\"ignored\":true}"),
            contentFingerprint: "phase1-ignored-json",
            customAlias: "scratch-ignore"
        ))

        let orchestrator = WorkflowOrchestrator(
            repository: repo,
            store: WorkflowPersistenceStore(mode: .ephemeral),
            taskEngine: TaskEngine()
        )
        let toolboxStore = ArchiveConvertStore(repository: repo, taskEngine: TaskEngine())
        let toolboxPlugin = ArchiveConvertPlugin(store: toolboxStore)
        orchestrator.availablePluginSteps = toolboxPlugin.flowSteps.map {
            RegisteredPluginFlowStep(pluginID: ArchiveConvertPlugin.pluginID, descriptor: $0)
        }
        orchestrator.pluginStepExecutor = { pluginID, stepID, inputs, params in
            XCTAssertEqual(pluginID, ArchiveConvertPlugin.pluginID)
            return try await toolboxPlugin.executeFlowStep(stepID: stepID, inputs: inputs, parameters: params)
        }

        let flow = SerialWorkflowDefinition(
            name: "Filter + Skip Failed JSON",
            steps: [
                WorkflowStep(kind: .filterItems(allowedKinds: [.text], minKB: nil, maxKB: nil, nameContains: "report")),
                WorkflowStep(kind: .pluginStep(
                    pluginID: ArchiveConvertPlugin.pluginID,
                    stepID: "toolbox.jsonFormat",
                    title: "JSON",
                    parameters: ["compact": .bool(true), "sortedKeys": .bool(true)]
                )),
                WorkflowStep(kind: .deliverOutput(copyTextToPasteboard: false, saveToDesk: true, exportDirectoryPath: nil))
            ],
            itemErrorPolicy: .skipFailedItems
        )
        orchestrator.saveWorkflow(flow)

        let outputs = await orchestrator.runWorkflow(
            id: flow.id,
            explicitAssetIDs: [goodText.id, badText.id, skippedByName.id]
        )
        XCTAssertEqual(outputs.count, 1)
        let record = try XCTUnwrap(orchestrator.runHistory.first)
        XCTAssertEqual(record.state, .succeeded)
        XCTAssertEqual(record.stepRecords[0].inputCount, 3)
        XCTAssertEqual(record.stepRecords[0].outputCount, 2)
        XCTAssertEqual(record.stepRecords[1].skippedItemCount, 1)
        XCTAssertEqual(record.stepRecords[1].outputCount, 1)

        // Undo / Redo editing verification
        orchestrator.selectedWorkflowID = flow.id
        XCTAssertFalse(orchestrator.canUndoSelectedWorkflow)
        orchestrator.mutateSelectedWorkflow { wf in
            wf.name = "Renamed Flow"
        }
        XCTAssertEqual(orchestrator.selectedWorkflow?.name, "Renamed Flow")
        XCTAssertTrue(orchestrator.canUndoSelectedWorkflow)
        orchestrator.undoSelectedWorkflow()
        XCTAssertEqual(orchestrator.selectedWorkflow?.name, "Filter + Skip Failed JSON")
        XCTAssertTrue(orchestrator.canRedoSelectedWorkflow)
        orchestrator.redoSelectedWorkflow()
        XCTAssertEqual(orchestrator.selectedWorkflow?.name, "Renamed Flow")
    }

    @MainActor
    func testPhase1FlowRecipesWeaveFlowExportImportSanitizationAndIslandDropPinCap() async throws {
        let blobs = try ManagedBlobStore(mode: .memoryOnly)
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobs)
        let orchestrator = WorkflowOrchestrator(
            repository: repo,
            store: WorkflowPersistenceStore(mode: .ephemeral),
            taskEngine: TaskEngine()
        )

        // 1. All 6 Flow Recipes instantiate valid workflows.
        for recipe in FlowRecipeID.allCases {
            let wf = orchestrator.cloneRecipe(recipe, localizedTitle: recipe.rawValue)
            let issues = WorkflowValidator.validate(wf, pluginSteps: orchestrator.availablePluginSteps)
            XCTAssertTrue(issues.isEmpty, "Recipe \(recipe.rawValue) failed validation: \(issues)")
        }

        // 2. `.weaveflow` export & import MUST strip host exportDirectoryPath and flag missing plugins.
        let sensitiveFlow = SerialWorkflowDefinition(
            name: "Shareable Export Flow",
            steps: [
                WorkflowStep(kind: .pluginStep(pluginID: "community.sample.ext", stepID: "ext.step", title: "Ext", parameters: [:])),
                WorkflowStep(kind: .deliverOutput(copyTextToPasteboard: false, saveToDesk: true, exportDirectoryPath: "/Users/alice/SecretFolder"))
            ]
        )
        orchestrator.saveWorkflow(sensitiveFlow)
        let exportedData = try orchestrator.exportWorkflowData(id: sensitiveFlow.id)
        let exportedJSON = try XCTUnwrap(String(data: exportedData, encoding: .utf8))
        XCTAssertFalse(exportedJSON.contains("/Users/alice/SecretFolder"))

        let (imported, missingPlugins) = try orchestrator.importWorkflow(
            from: exportedData,
            activePluginIDs: [ArchiveConvertPlugin.pluginID]
        )
        XCTAssertEqual(missingPlugins, ["community.sample.ext"])
        if case .deliverOutput(_, _, let importedExportDir) = imported.steps.last?.kind {
            XCTAssertNil(importedExportDir)
        } else {
            XCTFail("Expected deliverOutput step")
        }

        // 3. Island Drop-to-Flow pin cap strictly enforces max 3 slots.
        let ids = orchestrator.workflows.prefix(5).map(\.id)
        for id in ids {
            orchestrator.toggleIslandDropPin(id: id)
        }
        XCTAssertEqual(orchestrator.pinnedIslandDropWorkflows.count, WorkflowOrchestrator.maxPinnedIslandDropSlots)
    }

    @MainActor
    func testPhase1ToolboxAndClipboardFlowOperatorsAndDynamicWorkflowShortcuts() async throws {
        let blobs = try ManagedBlobStore(mode: .memoryOnly)
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobs)
        let taskEngine = TaskEngine()
        let toolboxPlugin = ArchiveConvertPlugin(store: ArchiveConvertStore(repository: repo, taskEngine: taskEngine))

        // 1. Toolbox structuredConvert (JSON -> YAML)
        let jsonIn = PluginFlowItem(kind: .text, data: Data("{\"name\":\"Weave\",\"v\":2}".utf8), text: "{\"name\":\"Weave\",\"v\":2}", stem: "cfg", fileExtension: "json")
        let yamlOut = try await toolboxPlugin.executeFlowStep(
            stepID: "toolbox.structuredConvert",
            inputs: [jsonIn],
            parameters: ["sourceFormat": .string("json"), "targetFormat": .string("yaml")]
        )
        XCTAssertEqual(yamlOut.count, 1)
        XCTAssertEqual(yamlOut[0].fileExtension, "yaml")
        XCTAssertTrue(yamlOut[0].text?.contains("Weave") == true)

        // 2. Toolbox imageTargetCompress
        let pngBytes = try makeTestImageData()
        let imgIn = PluginFlowItem(kind: .image, data: pngBytes, stem: "sample", fileExtension: "png")
        let compressedOut = try await toolboxPlugin.executeFlowStep(
            stepID: "toolbox.imageTargetCompress",
            inputs: [imgIn],
            parameters: ["targetKB": .double(100)]
        )
        XCTAssertEqual(compressedOut.count, 1)
        XCTAssertEqual(compressedOut[0].kind, .image)
        XCTAssertFalse(compressedOut[0].data.isEmpty)

        // 3. Toolbox pdfMerge + pdfRenderImages
        let docA = PDFDocument()
        let pageA = PDFPage(image: NSImage(size: NSSize(width: 120, height: 120), flipped: false) { rect in
            NSColor.systemTeal.setFill()
            rect.fill()
            return true
        })!
        docA.insert(pageA, at: 0)
        let pdfBytesA = try XCTUnwrap(docA.dataRepresentation())
        let pdfIn1 = PluginFlowItem(kind: .file, data: pdfBytesA, stem: "doc1", fileExtension: "pdf")
        let pdfIn2 = PluginFlowItem(kind: .file, data: pdfBytesA, stem: "doc2", fileExtension: "pdf")
        let mergedPDF = try await toolboxPlugin.executeFlowStep(
            stepID: "toolbox.pdfMerge",
            inputs: [pdfIn1, pdfIn2],
            parameters: ["documentName": .string("merged-pack")]
        )
        XCTAssertEqual(mergedPDF.count, 1)
        XCTAssertEqual(PDFDocument(data: mergedPDF[0].data)?.pageCount, 2)

        let renderedPages = try await toolboxPlugin.executeFlowStep(
            stepID: "toolbox.pdfRenderImages",
            inputs: mergedPDF,
            parameters: ["dpi": .double(72), "format": .string("png")]
        )
        XCTAssertEqual(renderedPages.count, 2)
        XCTAssertEqual(renderedPages[0].kind, .image)

        // 4. ClipboardPlugin Flow operators (textTransform + mergeText)
        let isolatedBoard = NSPasteboard(name: NSPasteboard.Name("com.willxue.pw.test.clipflow.\(UUID().uuidString)"))
        let clipStore = try ClipboardStore.makeDefault(memoryOnly: true, allowPersistentUpgrade: false, board: isolatedBoard)
        let clipPlugin = ClipboardPlugin(store: clipStore, liveMonitoring: false)
        let transformed = try await clipPlugin.executeFlowStep(
            stepID: "clipboard.flow.textTransform",
            inputs: [PluginFlowItem(kind: .text, data: Data("hello world".utf8), text: "hello world", stem: "note", fileExtension: "txt")],
            parameters: ["transform": .string("uppercase")]
        )
        XCTAssertEqual(transformed.first?.text, "HELLO WORLD")

        let merged = try await clipPlugin.executeFlowStep(
            stepID: "clipboard.flow.mergeText",
            inputs: [
                PluginFlowItem(kind: .text, data: Data("Alpha".utf8), text: "Alpha", stem: "a", fileExtension: "txt"),
                PluginFlowItem(kind: .text, data: Data("Beta".utf8), text: "Beta", stem: "b", fileExtension: "txt")
            ],
            parameters: ["separator": .string("divider")]
        )
        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged[0].text, "Alpha\n\n---\n\nBeta")

        // 5. FlowPlugin dynamic workflow shortcuts + stepTimeout sync + GlobalShortcutManager pruning
        let orchestrator = WorkflowOrchestrator(
            repository: repo,
            store: WorkflowPersistenceStore(mode: .ephemeral),
            taskEngine: taskEngine
        )
        let runner = FlowPresetRunner(repository: repo, taskEngine: taskEngine)
        let flowPlugin = FlowPlugin(runner: runner, orchestrator: orchestrator)
        await flowPlugin.refreshMenuBarSnapshot()
        XCTAssertEqual(flowPlugin.shortcutDescriptors.count, orchestrator.workflows.count)

        await flowPlugin.handleSettingChanged(key: "flowDefaultStepTimeoutSeconds", value: .string("60"))
        XCTAssertEqual(orchestrator.defaultStepTimeoutSeconds, 60)

        let fakeRegistrar = Phase1NoOpRegistrar()
        let shortcutManager = GlobalShortcutManager(registrar: fakeRegistrar)
        shortcutManager.registerPluginShortcuts(flowPlugin.shortcutDescriptors)
        let initialDynamicCount = shortcutManager.dynamicDescriptors.count
        XCTAssertEqual(initialDynamicCount, orchestrator.workflows.count)

        let removedID = try XCTUnwrap(orchestrator.workflows.last?.id)
        orchestrator.deleteWorkflow(id: removedID)
        await flowPlugin.refreshMenuBarSnapshot()
        shortcutManager.pruneDynamicShortcuts(
            ownerID: FlowPlugin.pluginID,
            keeping: Set(flowPlugin.shortcutDescriptors.map(\.id))
        )
        XCTAssertEqual(shortcutManager.dynamicDescriptors.count, initialDynamicCount - 1)
        XCTAssertNil(shortcutManager.dynamicDescriptors["\(FlowPlugin.pluginID).run.\(removedID.uuidString)"])
    }

    @MainActor
    func testPhase1RefactoredFlowStudioRendersInLightDarkAndOpaqueModes() async throws {
        let blobs = try ManagedBlobStore(mode: .memoryOnly)
        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: blobs)
        let orchestrator = WorkflowOrchestrator(
            repository: repo,
            store: WorkflowPersistenceStore(mode: .ephemeral),
            taskEngine: TaskEngine()
        )
        orchestrator.stageInlineText("Sample Flow Studio preview text")

        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let zhTable = (try? TestResourceCatalogLoader.loadLanguageTable("zh-Hans", repoRoot: repoRoot)) ?? [:]
        let localizer: (String) -> String = { key in zhTable[key] ?? key }

        let modes: [(ColorScheme, Bool, String)] = [
            (.light, false, "flow-studio-light.png"),
            (.dark, false, "flow-studio-dark.png"),
            (.dark, true, "flow-studio-dark-opaque.png")
        ]
        for (scheme, opaque, filename) in modes {
            let root = ZStack {
                JadeWallpaper()
                FlowHubView(
                    orchestrator: orchestrator,
                    activePluginIDs: [ArchiveConvertPlugin.pluginID, ClipboardPlugin.pluginID],
                    localize: localizer
                )
                .padding(10)
            }
            .frame(width: 1220, height: 780)
            .environment(\.colorScheme, scheme)
            .environment(\.jadeAccentMaterial, .imperialEmerald)
            .environment(\.jadeForceOpaqueFallback, opaque)

            let hosting = NSHostingView(rootView: root)
            hosting.frame = NSRect(x: 0, y: 0, width: 1220, height: 780)
            hosting.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
            hosting.layoutSubtreeIfNeeded()
            let rep = try XCTUnwrap(hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds))
            hosting.cacheDisplay(in: hosting.bounds, to: rep)
            let cg = try XCTUnwrap(rep.cgImage)
            XCTAssertGreaterThan(cg.width, 0)
            XCTAssertGreaterThan(cg.height, 0)
            if let proofDir = ProcessInfo.processInfo.environment["FLOW_P1_PROOF_DIR"] ?? ProcessInfo.processInfo.environment["TEST_RUNNER_FLOW_P1_PROOF_DIR"], !proofDir.isEmpty {
                let dirURL = URL(fileURLWithPath: proofDir, isDirectory: true)
                try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
                let png = try XCTUnwrap(CaptureFlowImageService.encodePNG(cg))
                try png.write(to: dirURL.appendingPathComponent(filename), options: .atomic)
            }
        }
    }

    // MARK: - Phase 1 Flow Sandbox, Spill-File Data Integrity & Mist Shield Regressions (P0-1, P1-10, P1-12)

    func testPhase1FlowTempArtifactManagerRejectsExternalAndSymlinkPaths() throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let spillManager = FlowTempArtifactManager(runID: UUID())
        defer { spillManager.cleanup() }

        let largePayload = Data(repeating: 0x41, count: FlowTempArtifactManager.inlineMemoryThresholdBytes + 128)
        let spilled = spillManager.spillIfLarge(largePayload, fileExtension: "txt")
        let trustedFile = try XCTUnwrap(spilled.fileURL)
        XCTAssertTrue(spillManager.containsTrustedSpillFile(trustedFile))

        let outsideFile = tempDir.appendingPathComponent("outside.txt")
        try Data("secret".utf8).write(to: outsideFile)
        XCTAssertFalse(spillManager.containsTrustedSpillFile(outsideFile))

        let symlinkInside = spillManager.runDirectory.appendingPathComponent("evil-link.txt")
        try FileManager.default.createSymbolicLink(at: symlinkInside, withDestinationURL: outsideFile)
        XCTAssertFalse(spillManager.containsTrustedSpillFile(symlinkInside))
    }

    @MainActor
    func testPhase1FlowPluginArchiveAndCleanReadSpilledFileURLPayloads() async throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let spilledTextFile = tempDir.appendingPathComponent("spilled-note.txt")
        try Data("Hello   Spilled\n\n\nWorld".utf8).write(to: spilledTextFile)

        let repo = try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
        let engine = TaskEngine()
        let runner = FlowPresetRunner(repository: repo, taskEngine: engine)
        let orchestrator = WorkflowOrchestrator(
            repository: repo,
            store: WorkflowPersistenceStore(mode: .ephemeral),
            taskEngine: engine
        )
        let flowPlugin = FlowPlugin(
            runner: runner,
            orchestrator: orchestrator,
            hostActions: FlowPluginHostActions()
        )
        let eventBus = KernelEventBus()
        let ctx = PluginContext(
            pluginID: FlowPlugin.pluginID,
            grantedCapabilities: [.assetStoreReadWrite, .localVision, .pasteboardWrite],
            kernelVersion: SemanticVersion(major: 0, minor: 1, patch: 0),
            services: PluginContextServices(eventBus: eventBus)
        )
        try await flowPlugin.activate(context: ctx)
        defer { Task { await flowPlugin.deactivate() } }

        // Spilled item has empty inline `data` and payload on disk via `fileURL` (`P1-12`).
        let spilledItem = PluginFlowItem(
            kind: .text,
            data: Data(),
            text: nil,
            stem: "spilled-note",
            fileExtension: "txt",
            fileURL: spilledTextFile
        )
        let zipped = try await flowPlugin.executeFlowStep(
            stepID: FlowPresetID.bundleArchiveZip.rawValue,
            inputs: [spilledItem],
            parameters: ["archiveName": .string("SpillCheck")]
        )
        let zipItem = try XCTUnwrap(zipped.first)
        XCTAssertFalse(zipItem.data.isEmpty)

        // Extract archive and verify the spilled bytes were NOT zeroed out!
        let zipFileURL = tempDir.appendingPathComponent("SpillCheck.zip")
        try zipItem.data.write(to: zipFileURL)
        let zipService = SafeZipArchiveService()
        let extractDir = tempDir.appendingPathComponent("extracted", isDirectory: true)
        try FileManager.default.createDirectory(at: extractDir, withIntermediateDirectories: true)
        let extractedFiles = try zipService.extractSafeArchive(fileURL: zipFileURL, destinationRoot: extractDir)
        let extractedFile = try XCTUnwrap(extractedFiles.first)
        XCTAssertEqual(try String(contentsOf: extractedFile, encoding: .utf8), "Hello   Spilled\n\n\nWorld")

        // Also verify FlowPlugin Island Widget masks custom workflow names and blocks actions under Mist Shield (`P1-10`).
        orchestrator.saveWorkflow(SerialWorkflowDefinition(name: "Confidential Payroll Export", steps: []))
        let unmasked = await flowPlugin.renderIslandWidget(
            widgetID: "flow.quickRuns",
            size: .wide2x1,
            isCompartment: false,
            fieldValues: [:]
        )
        let unmaskedJSON = String(decoding: try JSONEncoder().encode(unmasked), as: UTF8.self)
        XCTAssertTrue(unmaskedJSON.contains("Confidential Payroll Export"))

        await eventBus.publish(.mistShieldChanged(enabled: true))
        try? await Task.sleep(nanoseconds: 50_000_000)
        let masked = await flowPlugin.renderIslandWidget(
            widgetID: "flow.quickRuns",
            size: .wide2x1,
            isCompartment: false,
            fieldValues: [:]
        )
        let maskedJSON = String(decoding: try JSONEncoder().encode(masked), as: UTF8.self)
        XCTAssertFalse(maskedJSON.contains("Confidential Payroll Export"))
        guard case .flowDeck(_, let redactedModel) = masked.nodes.first else {
            return XCTFail("Expected a Mist-redacted flowDeck widget")
        }
        XCTAssertEqual(redactedModel.status, .mistRedacted)
        XCTAssertTrue(redactedModel.items.isEmpty)
        XCTAssertEqual(redactedModel.totalCount, 0)
    }

    @MainActor
    func testFlowPluginWorkspaceProfileEventAndPhase2StudioRendering() async throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let blobs = try ManagedBlobStore(mode: .persistent(rootURL: tempDir.appendingPathComponent("blobs", isDirectory: true)))
        let repo = try SQLiteAssetRepository(
            mode: .persistent(databaseURL: tempDir.appendingPathComponent("desk.sqlite")),
            blobStore: blobs
        )
        let store = WorkflowPersistenceStore(mode: .persistent(fileURL: tempDir.appendingPathComponent("workflows.json")))
        let taskEngine = TaskEngine()
        let orchestrator = WorkflowOrchestrator(
            repository: repo,
            store: store,
            taskEngine: taskEngine,
            ocrService: CountingWorkflowOCRService(resultText: "Phase2")
        )
        let runner = FlowPresetRunner(repository: repo, taskEngine: taskEngine)
        let flowPlugin = FlowPlugin(runner: runner, orchestrator: orchestrator)
        let eventBus = KernelEventBus()
        let ctx = PluginContext(
            pluginID: FlowPlugin.pluginID,
            grantedCapabilities: [.assetStoreReadWrite, .localVision, .pasteboardWrite],
            kernelVersion: SemanticVersion(major: 0, minor: 1, patch: 0),
            services: PluginContextServices(eventBus: eventBus)
        )
        try await flowPlugin.activate(context: ctx)
        defer { Task { await flowPlugin.deactivate() } }

        let splitWF = FlowRecipeID.screenshotSplitOCRAndFrame.instantiateWorkflow(name: "Visual Split Flow")
        var taggedSplit = splitWF
        taggedSplit.workspaceProfileIDs = ["visualCapture"]
        orchestrator.saveWorkflow(taggedSplit)

        let branchWF = FlowRecipeID.smartImageSizeRoute.instantiateWorkflow(name: "Coding Branch Flow")
        var taggedBranch = branchWF
        taggedBranch.workspaceProfileIDs = ["coding"]
        orchestrator.saveWorkflow(taggedBranch)

        // Publishing workspaceProfileChanged updates orchestrator & FlowPlugin menuBarItems.
        await eventBus.publish(.workspaceProfileChanged(profileID: "coding"))
        try? await Task.sleep(nanoseconds: 80_000_000)
        XCTAssertEqual(orchestrator.activeWorkspaceProfileID, "coding")
        XCTAssertEqual(flowPlugin.menuBarItems.first?.titleKey, "Coding Branch Flow")

        await eventBus.publish(.workspaceProfileChanged(profileID: "visualCapture"))
        try? await Task.sleep(nanoseconds: 80_000_000)
        XCTAssertEqual(orchestrator.activeWorkspaceProfileID, "visualCapture")
        XCTAssertEqual(flowPlugin.menuBarItems.first?.titleKey, "Visual Split Flow")

        // Verify FlowHubView renders Phase 2 Branch + Split + Profiles cleanly in Light, Dark, and Dark Reduce Transparency.
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let zhTable = (try? TestResourceCatalogLoader.loadLanguageTable("zh-Hans", repoRoot: repoRoot)) ?? [:]
        let localizer: (String) -> String = { key in zhTable[key] ?? key }

        let watchDir = tempDir.appendingPathComponent("Invoices", isDirectory: true)
        try FileManager.default.createDirectory(at: watchDir, withIntermediateDirectories: true)
        _ = orchestrator.addFolderWatchRule(directoryURL: watchDir, workflowID: taggedBranch.id, allowedExtensions: ["png", "pdf"])
        _ = orchestrator.addCustomAutoRule(name: "大图自动分流", assetKind: .image, minItemCount: 1, titleContains: "", targetWorkflowID: taggedBranch.id)
        orchestrator.selectedWorkflowID = taggedBranch.id

        let proofDir = ProcessInfo.processInfo.environment["WEAVE_FLOW_P2_PROOF_DIR"]
            ?? ProcessInfo.processInfo.environment["TEST_RUNNER_WEAVE_FLOW_P2_PROOF_DIR"]
        let modes: [(ColorScheme, Bool, String)] = [
            (.light, false, "flow-p2-light.png"),
            (.dark, false, "flow-p2-dark.png"),
            (.dark, true, "flow-p2-dark-opaque.png")
        ]
        for (scheme, opaque, filename) in modes {
            let root = ZStack {
                JadeWallpaper()
                FlowHubView(
                    runner: runner,
                    orchestrator: orchestrator,
                    localize: localizer,
                    workspaceProfileOptions: [
                        FlowWorkspaceProfileOption(id: "coding", title: localizer("profile.coding")),
                        FlowWorkspaceProfileOption(id: "visualCapture", title: localizer("profile.visualCapture")),
                        FlowWorkspaceProfileOption(id: "focusPresentation", title: localizer("profile.focusPresentation"))
                    ]
                )
                .padding(10)
            }
            .frame(width: 1220, height: 780)
            .environment(\.colorScheme, scheme)
            .environment(\.jadeAccentMaterial, .imperialEmerald)
            .environment(\.jadeForceOpaqueFallback, opaque)

            let hosting = NSHostingView(rootView: root)
            hosting.frame = NSRect(x: 0, y: 0, width: 1220, height: 780)
            hosting.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
            hosting.layoutSubtreeIfNeeded()
            let rep = try XCTUnwrap(hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds))
            hosting.cacheDisplay(in: hosting.bounds, to: rep)
            let cg = try XCTUnwrap(rep.cgImage)
            XCTAssertGreaterThanOrEqual(cg.width, 1220)
            XCTAssertGreaterThanOrEqual(cg.height, 780)
            if let proofDir, !proofDir.isEmpty {
                let dirURL = URL(fileURLWithPath: proofDir, isDirectory: true)
                try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
                let png = try XCTUnwrap(CaptureFlowImageService.encodePNG(cg))
                try png.write(to: dirURL.appendingPathComponent(filename), options: .atomic)
            }
        }
    }

    @MainActor
    func testFlowPhase3OnDeviceAIAndStudioRenderingProof() async throws {
        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let blobs = try ManagedBlobStore(mode: .persistent(rootURL: tempDir.appendingPathComponent("blobs", isDirectory: true)))
        let repo = try SQLiteAssetRepository(
            mode: .persistent(databaseURL: tempDir.appendingPathComponent("desk.sqlite")),
            blobStore: blobs
        )
        let store = WorkflowPersistenceStore(mode: .persistent(fileURL: tempDir.appendingPathComponent("workflows.json")))
        let taskEngine = TaskEngine()
        let orchestrator = WorkflowOrchestrator(
            repository: repo,
            store: store,
            taskEngine: taskEngine,
            ocrService: CountingWorkflowOCRService(resultText: "Phase3")
        )
        let runner = FlowPresetRunner(repository: repo, taskEngine: taskEngine)

        let aiWF = FlowRecipeID.ocrExtractStructuredJSON.instantiateWorkflow(name: "OCR · 端侧提取 JSON")
        orchestrator.saveWorkflow(aiWF)
        orchestrator.selectedWorkflowID = aiWF.id
        orchestrator.selectedStepID = aiWF.steps[1].id

        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let zhTable = (try? TestResourceCatalogLoader.loadLanguageTable("zh-Hans", repoRoot: repoRoot)) ?? [:]
        let localizer: (String) -> String = { key in zhTable[key] ?? key }

        let proofDir = ProcessInfo.processInfo.environment["FLOW_PHASE3_PROOF_DIR"]
            ?? ProcessInfo.processInfo.environment["TEST_RUNNER_FLOW_PHASE3_PROOF_DIR"]
        let modes: [(ColorScheme, Bool, String)] = [
            (.light, false, "flow-p3-light.png"),
            (.dark, false, "flow-p3-dark.png"),
            (.dark, true, "flow-p3-dark-opaque.png")
        ]
        for (scheme, opaque, filename) in modes {
            let root = ZStack {
                JadeWallpaper()
                FlowHubView(
                    runner: runner,
                    orchestrator: orchestrator,
                    localize: localizer,
                    workspaceProfileOptions: [
                        FlowWorkspaceProfileOption(id: "coding", title: localizer("profile.coding")),
                        FlowWorkspaceProfileOption(id: "visualCapture", title: localizer("profile.visualCapture"))
                    ]
                )
                .padding(10)
            }
            .frame(width: 1220, height: 780)
            .environment(\.colorScheme, scheme)
            .environment(\.jadeAccentMaterial, .imperialEmerald)
            .environment(\.jadeForceOpaqueFallback, opaque)

            let hosting = NSHostingView(rootView: root)
            hosting.frame = NSRect(x: 0, y: 0, width: 1220, height: 780)
            hosting.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
            hosting.layoutSubtreeIfNeeded()
            let rep = try XCTUnwrap(hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds))
            hosting.cacheDisplay(in: hosting.bounds, to: rep)
            let cg = try XCTUnwrap(rep.cgImage)
            XCTAssertGreaterThanOrEqual(cg.width, 1220)
            XCTAssertGreaterThanOrEqual(cg.height, 780)
            if let proofDir, !proofDir.isEmpty {
                let dirURL = URL(fileURLWithPath: proofDir, isDirectory: true)
                try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
                let png = try XCTUnwrap(CaptureFlowImageService.encodePNG(cg))
                try png.write(to: dirURL.appendingPathComponent(filename), options: .atomic)
            }
        }
    }

    @MainActor
    func testInfoPlistDeclaresWeaveFlowDocumentAssociationAndControllerRoutesIncomingFileToSecurityReview() async throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let plistURL = repoRoot.appendingPathComponent("WeavePivot/Resources/Info.plist")
        let plistData = try Data(contentsOf: plistURL)
        let plistObj = try XCTUnwrap(
            PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any]
        )

        let docTypes = try XCTUnwrap(plistObj["CFBundleDocumentTypes"] as? [[String: Any]])
        let weaveFlowDoc = try XCTUnwrap(docTypes.first { ($0["CFBundleTypeName"] as? String) == "WeavePivot Flow Recipe" })
        XCTAssertEqual(weaveFlowDoc["LSHandlerRank"] as? String, "Owner")
        XCTAssertEqual(weaveFlowDoc["CFBundleTypeRole"] as? String, "Editor")
        XCTAssertEqual(weaveFlowDoc["LSItemContentTypes"] as? [String], ["com.willxue.pw.weavepivot.weaveflow"])
        XCTAssertEqual(weaveFlowDoc["CFBundleTypeExtensions"] as? [String], ["weaveflow"])

        let exportedTypes = try XCTUnwrap(plistObj["UTExportedTypeDeclarations"] as? [[String: Any]])
        let uti = try XCTUnwrap(exportedTypes.first { ($0["UTTypeIdentifier"] as? String) == "com.willxue.pw.weavepivot.weaveflow" })
        XCTAssertEqual(uti["UTTypeConformsTo"] as? [String], ["public.json", "public.data"])
        let tagSpec = try XCTUnwrap(uti["UTTypeTagSpecification"] as? [String: Any])
        XCTAssertEqual(tagSpec["public.filename-extension"] as? [String], ["weaveflow"])

        let infoStrings = try TestResourceCatalogLoader.loadLanguageTable("zh-Hans", repoRoot: repoRoot)
        XCTAssertEqual(infoStrings["WeavePivot Flow Recipe"], "织枢织流配方")

        let tempDir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let sampleWorkflow = SerialWorkflowDefinition(
            name: "Double Clicked Recipe",
            steps: [
                WorkflowStep(kind: .onDeviceAI(task: .summarize, instruction: "", outputFormat: .json)),
                WorkflowStep(kind: .deliverOutput(copyTextToPasteboard: true, saveToDesk: true, exportDirectoryPath: nil))
            ]
        )
        let fileURL = tempDir.appendingPathComponent("opened-from-finder.weaveflow")
        try WeaveFlowExportDocument(workflow: sampleWorkflow).encodedJSON().write(to: fileURL, options: .atomic)

        let symlinkURL = tempDir.appendingPathComponent("symlinked.weaveflow")
        try FileManager.default.createSymbolicLink(at: symlinkURL, withDestinationURL: fileURL)

        let controller = ApplicationController(automated: true)
        controller.launch()
        defer { controller.cleanUp() }

        let countBefore = controller.workflowOrchestrator.workflows.count

        // Symlink file must fail safely without opening a review or importing.
        let symlinkOpened = await controller.handleIncomingOpenURL(symlinkURL)
        XCTAssertFalse(symlinkOpened)
        XCTAssertNil(controller.workflowOrchestrator.pendingImportReview)
        XCTAssertEqual(controller.workflowOrchestrator.workflows.count, countBefore)

        // Real `.weaveflow` file switches to `.flow` tab and presents Security Review Card without silent import.
        let opened = await controller.handleIncomingOpenURL(fileURL)
        XCTAssertTrue(opened)
        XCTAssertEqual(controller.selectedHubTab, .flow)
        XCTAssertNil(controller.selectedDynamicPluginTabID)
        let review = try XCTUnwrap(controller.workflowOrchestrator.pendingImportReview)
        XCTAssertEqual(review.sanitizedWorkflow.name, "Double Clicked Recipe")
        XCTAssertTrue(review.usesOnDeviceAI)
        XCTAssertEqual(controller.workflowOrchestrator.workflows.count, countBefore, "Double-clicking in Finder must NOT silently import before user approval")
    }

    func testFlowWeftConnectorProgressAndSingleShotFailureShakePhysics() {
        // 1. Connector status & fillProgress mapping across pending / running / succeeded / failed / skipped
        XCTAssertEqual(FlowWeftMotion.connectorStatus(stepEnabled: true, stepRunState: nil), .pending)
        XCTAssertEqual(FlowWeftMotion.connectorStatus(stepEnabled: true, stepRunState: .queued), .pending)
        XCTAssertEqual(FlowWeftMotion.connectorStatus(stepEnabled: true, stepRunState: .running), .running)
        XCTAssertEqual(FlowWeftMotion.connectorStatus(stepEnabled: true, stepRunState: .succeeded), .succeeded)
        XCTAssertEqual(FlowWeftMotion.connectorStatus(stepEnabled: true, stepRunState: .failed), .failed)
        XCTAssertEqual(FlowWeftMotion.connectorStatus(stepEnabled: true, stepRunState: .cancelled), .skipped)
        XCTAssertEqual(FlowWeftMotion.connectorStatus(stepEnabled: false, stepRunState: .succeeded), .skipped)

        XCTAssertEqual(FlowWeftMotion.targetFillProgress(for: .pending), 0.0, accuracy: 0.0001)
        XCTAssertEqual(FlowWeftMotion.targetFillProgress(for: .running), 0.38, accuracy: 0.0001)
        XCTAssertEqual(FlowWeftMotion.targetFillProgress(for: .succeeded), 1.0, accuracy: 0.0001)
        XCTAssertEqual(FlowWeftMotion.targetFillProgress(for: .failed), 0.0, accuracy: 0.0001)
        XCTAssertEqual(FlowWeftMotion.targetFillProgress(for: .skipped), 0.0, accuracy: 0.0001)

        // 2. Damped 2-cycle single-shot horizontal failure micro-shake (±2.5 pt, rests at 0 at integer boundaries)
        for boundary: CGFloat in [0.0, 1.0, 2.0, 3.0] {
            XCTAssertEqual(FlowWeftMotion.failureShakeOffsetX(token: boundary, reduceMotion: false), 0.0, accuracy: 0.0001)
        }
        let earlyPeak = FlowWeftMotion.failureShakeOffsetX(token: 0.125, reduceMotion: false)
        let secondCycleOpposite = FlowWeftMotion.failureShakeOffsetX(token: 0.375, reduceMotion: false)
        let latePeak = FlowWeftMotion.failureShakeOffsetX(token: 0.625, reduceMotion: false)
        XCTAssertGreaterThan(earlyPeak, 1.5)
        XCTAssertLessThanOrEqual(earlyPeak, 2.5)
        XCTAssertLessThan(secondCycleOpposite, -1.0)
        XCTAssertGreaterThan(latePeak, 0.5)
        XCTAssertLessThan(latePeak, earlyPeak, "Second cycle must dampen below first cycle amplitude")

        // 3. Reduce Motion strictly suppresses horizontal shake displacement across all phases
        for sample: CGFloat in [0.0, 0.125, 0.375, 0.625, 1.125] {
            XCTAssertEqual(FlowWeftMotion.failureShakeOffsetX(token: sample, reduceMotion: true), 0.0, accuracy: 0.0001)
        }
    }
}

@MainActor
private final class Phase1NoOpRegistrar: GlobalShortcutRegistrar {
    private var nextID: UInt32 = 1

    func register(combination: KeyCombination, handler: @escaping @MainActor () -> Void) -> GlobalShortcutRegistrationResult {
        _ = combination
        _ = handler
        let token = GlobalShortcutRegistrationToken(id: nextID)
        nextID &+= 1
        return .registered(token)
    }

    func unregister(token: GlobalShortcutRegistrationToken) {
        _ = token
    }

    func unregisterAll() {}
}
