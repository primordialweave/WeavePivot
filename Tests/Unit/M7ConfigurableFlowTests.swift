import CoreGraphics
import Foundation
import XCTest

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
}
