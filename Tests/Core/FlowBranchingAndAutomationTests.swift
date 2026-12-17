import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import WeavePluginKit
@testable import WeaveKernelCore
@testable import WeaveServices
@testable import WeaveFlowEngine
@testable import WeaveDesignSystem

private final class StubPhase2OCRService: TextRecognizing, @unchecked Sendable {
    let text: String
    init(text: String) { self.text = text }
    func recognizeText(in image: CGImage, languages: [String]) async throws -> String { text }
}

final class FlowBranchingAndAutomationTests: XCTestCase {
    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("weavepivot-flow-p2-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(
            at: dir,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        return dir
    }

    private func makePNGData(width: Int, height: Int) throws -> Data {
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
        ctx.setFillColor(CGColor(red: 0.14, green: 0.62, blue: 0.48, alpha: 1.0))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let cg = ctx.makeImage()!
        let data = NSMutableData()
        let dest = CGImageDestinationCreateWithData(data as CFMutableData, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, cg, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return data as Data
    }

    @MainActor
    private func makeOrchestrator(
        dir: URL,
        ocrText: String = "Invoice-2026\nTotal: 42"
    ) throws -> (WorkflowOrchestrator, SQLiteAssetRepository) {
        let dbURL = dir.appendingPathComponent("desk.sqlite")
        let blobDir = dir.appendingPathComponent("blobs", isDirectory: true)
        let blobs = try ManagedBlobStore(mode: .persistent(rootURL: blobDir))
        let repo = try SQLiteAssetRepository(mode: .persistent(databaseURL: dbURL), blobStore: blobs)
        let store = WorkflowPersistenceStore(mode: .persistent(fileURL: dir.appendingPathComponent("workflows.json")))
        let engine = TaskEngine()
        let orchestrator = WorkflowOrchestrator(
            repository: repo,
            store: store,
            taskEngine: engine,
            ocrService: StubPhase2OCRService(text: ocrText)
        )
        return (orchestrator, repo)
    }

    // MARK: - FLOW-P2-03: Cross-Step Variables & Context Expressions

    func testExpressionEvaluatorResolvesVariablesDateFormatsAndSanitizesFilenames() {
        var comps = DateComponents()
        comps.calendar = Calendar(identifier: .gregorian)
        comps.timeZone = TimeZone(secondsFromGMT: 0)
        comps.year = 2026
        comps.month = 12
        comps.day = 13
        comps.hour = 9
        comps.minute = 5
        comps.second = 42
        let fixedDate = comps.date!

        let step1 = WorkflowStepOutputSnapshot(
            stepNumber: 1,
            stepID: UUID(),
            text: "Invoice/2026:Q4\nSecond Line",
            itemCount: 3,
            primaryStem: "capture"
        )
        let ctx = WorkflowExpressionContext(
            stepOutputs: [1: step1],
            sourceApp: "Figma",
            clipboardText: "SecretClip",
            date: fixedDate,
            timeZone: TimeZone(secondsFromGMT: 0)!,
            itemIndex: 2,
            originalStem: "screen",
            fileExtension: "png"
        )

        let raw = WorkflowExpressionEvaluator.evaluate(
            "{sourceApp}-{date:yyyy-MM}-{step1.count}-{clipboard}-{index}",
            context: ctx,
            sanitizeForFilename: false
        )
        XCTAssertEqual(raw, "Figma-2026-12-3-SecretClip-02")

        // Filename sanitization flattens path separators & takes only first line of step text.
        let safeFile = WorkflowExpressionEvaluator.evaluate(
            "{step1.text}_{date:yyyy-MM}_{name}_{index}",
            context: ctx,
            sanitizeForFilename: true
        )
        XCTAssertEqual(safeFile, "Invoice-2026-Q4_2026-12_screen_02")
        XCTAssertFalse(safeFile.contains("/"))
        XCTAssertFalse(safeFile.contains(":"))

        // Validation accepts `{date:yyyy-MM}` while rejecting raw colons or traversal formats.
        XCTAssertTrue(WorkflowValidator.isSafeSingleNameComponent("weave_{date:yyyy-MM}_{index}"))
        XCTAssertFalse(WorkflowValidator.isSafeSingleNameComponent("weave:bad_{index}"))
        XCTAssertFalse(WorkflowValidator.isSafeSingleNameComponent("weave_{date:../etc}"))
    }

    @MainActor
    func testPipelineCrossStepExpressionsHonorMistShieldForClipboard() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let (orchestrator, _) = try makeOrchestrator(dir: dir, ocrText: "AlphaReport")

        let pngData = try makePNGData(width: 64, height: 64)
        let inputFile = dir.appendingPathComponent("shot.png")
        try pngData.write(to: inputFile)

        // Capture parameters resolved by a plugin step to verify expression propagation.
        final class ParamCaptureBox: @unchecked Sendable {
            private let lock = NSLock()
            var captured: [String: PluginSettingValue] = [:]
            func record(_ p: [String: PluginSettingValue]) { lock.withLock { captured = p } }
        }
        let paramBox = ParamCaptureBox()

        let workflow = SerialWorkflowDefinition(
            name: "Expr Flow",
            steps: [
                WorkflowStep(kind: .ocrExtract(languages: [.enUS], cleanLineWraps: true)),
                WorkflowStep(kind: .renamePattern(template: "{step1.text}_{clipboard}_{date:yyyy-MM}_{index}")),
                WorkflowStep(kind: .pluginStep(
                    pluginID: "test.plugin",
                    stepID: "echo",
                    title: "Echo",
                    parameters: ["note": .string("count={step1.count};clip={clipboard}")]
                )),
                WorkflowStep(kind: .deliverOutput(copyTextToPasteboard: false, saveToDesk: true, exportDirectoryPath: nil))
            ]
        )

        // 1. Normal mode: resolves both {step1.text} and {clipboard}.
        orchestrator.saveWorkflow(workflow)
        orchestrator.isMistShieldActive = { false }
        orchestrator.currentClipboardTextProvider = { "ClipTag" }
        orchestrator.pluginStepExecutor = { _, _, items, params in
            paramBox.record(params)
            return items
        }

        let resultNormal = await orchestrator.runWorkflowRequest(id: workflow.id, fileURLs: [inputFile])
        XCTAssertEqual(resultNormal.record?.state, .succeeded)
        XCTAssertEqual(paramBox.captured["note"]?.stringValue, "count=1;clip=ClipTag")
        XCTAssertTrue(resultNormal.outputs.first?.title.hasPrefix("AlphaReport_ClipTag_") == true)

        // 2. Mist Shield active: {clipboard} MUST evaluate to empty string (zero leakage).
        orchestrator.isMistShieldActive = { true }
        let resultMist = await orchestrator.runWorkflowRequest(id: workflow.id, fileURLs: [inputFile])
        XCTAssertEqual(resultMist.record?.state, .succeeded)
        XCTAssertEqual(paramBox.captured["note"]?.stringValue, "count=1;clip=")
    }

    // MARK: - FLOW-P2-01: Conditional Branch (If / Route)

    @MainActor
    func testConditionalBranchRoutesByImageWidthAndValidatesConstraints() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let (orchestrator, _) = try makeOrchestrator(dir: dir)

        let wideFile = dir.appendingPathComponent("wide_banner.png")
        let smallFile = dir.appendingPathComponent("thumb.png")
        try makePNGData(width: 640, height: 120).write(to: wideFile)
        try makePNGData(width: 120, height: 120).write(to: smallFile)

        let branchStep = WorkflowStep(
            kind: .conditionalBranch(
                condition: .imageWidthAtLeast(400),
                thenSteps: [
                    WorkflowStep(kind: .renamePattern(template: "LARGE_{name}")),
                    WorkflowStep(kind: .convertImage(format: .jpeg, compressionQuality: 0.8, maxPixelDimension: 320, stripMetadata: true))
                ],
                elseSteps: [
                    WorkflowStep(kind: .renamePattern(template: "SMALL_{name}"))
                ],
                elsePassthrough: true
            )
        )
        let wf = SerialWorkflowDefinition(
            name: "Width Router",
            steps: [
                branchStep,
                WorkflowStep(kind: .deliverOutput(copyTextToPasteboard: false, saveToDesk: true, exportDirectoryPath: nil))
            ]
        )

        XCTAssertTrue(WorkflowValidator.validate(wf).isEmpty)

        await MainActor.run { orchestrator.saveWorkflow(wf) }
        let res = await orchestrator.runWorkflowRequest(id: wf.id, fileURLs: [wideFile, smallFile])
        XCTAssertEqual(res.record?.state, .succeeded)
        XCTAssertEqual(res.record?.stepRecords.first?.branchSummary, "A:1 · B:1")
        let titles = Set(res.outputs.map(\.title))
        XCTAssertTrue(titles.contains("LARGE_wide_banner.jpeg"))
        XCTAssertTrue(titles.contains("SMALL_thumb.png"))

        // Rejects invalid regex and nested control flow (> depth 1).
        let badRegexWF = SerialWorkflowDefinition(
            name: "Bad Regex",
            steps: [
                WorkflowStep(kind: .conditionalBranch(
                    condition: .filenameMatchesRegex("[unclosed"),
                    thenSteps: [],
                    elseSteps: [],
                    elsePassthrough: true
                ))
            ]
        )
        XCTAssertTrue(WorkflowValidator.validate(badRegexWF).contains {
            if case .invalidRegexPattern = $0 { return true }
            return false
        })

        let nestedWF = SerialWorkflowDefinition(
            name: "Nested",
            steps: [
                WorkflowStep(kind: .conditionalBranch(
                    condition: .assetKindIs(.image),
                    thenSteps: [WorkflowStepTemplate.splitTee.makeDefaultStep()],
                    elseSteps: [],
                    elsePassthrough: true
                ))
            ]
        )
        XCTAssertTrue(WorkflowValidator.validate(nestedWF).contains {
            if case .nestedControlFlowNotSupported = $0 { return true }
            return false
        })
    }

    func testWeaveFlowExportRecursivelySanitizesBranchExportPathsAndCollectsPlugins() throws {
        let nestedExport = WorkflowStep(
            kind: .deliverOutput(copyTextToPasteboard: false, saveToDesk: false, exportDirectoryPath: "/Users/alice/Private")
        )
        let nestedPlugin = WorkflowStep(
            kind: .pluginStep(pluginID: "community.sample", stepID: "s1", title: "S1", parameters: [:])
        )
        let wf = SerialWorkflowDefinition(
            name: "Shareable Branch Flow",
            steps: [
                WorkflowStep(kind: .splitTee(primarySteps: [nestedPlugin], secondarySteps: [nestedExport]))
            ],
            workspaceProfileIDs: ["coding"]
        )
        let doc = WeaveFlowExportDocument(workflow: wf)
        XCTAssertEqual(doc.requiredPluginIDs, ["community.sample"])
        XCTAssertTrue(doc.workflow.workspaceProfileIDs.isEmpty)

        let jsonData = try doc.encodedJSON()
        XCTAssertFalse(String(decoding: jsonData, as: UTF8.self).contains("/Users/alice"))

        let (decoded, required) = try WeaveFlowExportDocument.decodeSanitized(from: jsonData)
        XCTAssertEqual(required, ["community.sample"])
        if case .splitTee(_, let secondary) = decoded.steps.first?.kind,
           case .deliverOutput(_, let saveToDesk, let dirPath) = secondary.first?.kind {
            XCTAssertNil(dirPath)
            XCTAssertTrue(saveToDesk)
        } else {
            XCTFail("Expected sanitized splitTee secondary deliverOutput step")
        }
    }

    // MARK: - FLOW-P2-02: Multi-Branch Split (Tee)

    @MainActor
    func testSplitTeeExecutesDualBranchesConcurrentlyWithoutDuplicatingDeskCommits() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let (orchestrator, _) = try makeOrchestrator(dir: dir, ocrText: "DualBranchOCR")

        let pngFile = dir.appendingPathComponent("capture.png")
        try makePNGData(width: 240, height: 180).write(to: pngFile)

        var copiedTexts: [String] = []
        let splitWF = SerialWorkflowDefinition(
            name: "Split OCR & JPEG",
            steps: [
                WorkflowStep(kind: .splitTee(
                    primarySteps: [
                        WorkflowStep(kind: .ocrExtract(languages: [.enUS], cleanLineWraps: true)),
                        WorkflowStep(kind: .deliverOutput(copyTextToPasteboard: true, saveToDesk: false, exportDirectoryPath: nil))
                    ],
                    secondarySteps: [
                        WorkflowStep(kind: .convertImage(format: .jpeg, compressionQuality: 0.85, maxPixelDimension: 120, stripMetadata: true)),
                        WorkflowStep(kind: .deliverOutput(copyTextToPasteboard: false, saveToDesk: true, exportDirectoryPath: nil))
                    ]
                ))
            ]
        )

        await MainActor.run {
            orchestrator.onWritePasteboardText = { text in copiedTexts.append(text) }
            orchestrator.saveWorkflow(splitWF)
        }

        let res = await orchestrator.runWorkflowRequest(id: splitWF.id, fileURLs: [pngFile])
        XCTAssertEqual(res.record?.state, .succeeded)
        XCTAssertEqual(res.record?.stepRecords.first?.branchSummary, "A:1 · B:1")
        XCTAssertEqual(copiedTexts, ["DualBranchOCR"])
        // Exactly 1 image asset committed by Branch B (Branch A had saveToDesk: false, and top-level didn't double-commit).
        XCTAssertEqual(res.committedAssets.count, 1)
        XCTAssertEqual(res.committedAssets.first?.kind, .image)
    }

    func testAllPhase2RecipesValidateCleanly() {
        for recipe in FlowRecipeID.allCases {
            let wf = recipe.instantiateWorkflow(name: recipe.rawValue)
            XCTAssertTrue(
                WorkflowValidator.validate(wf).isEmpty,
                "Recipe \(recipe.rawValue) failed validation: \(WorkflowValidator.validate(wf))"
            )
        }
    }

    // MARK: - FLOW-P2-04: Zero-Polling FSEvents Folder Watch & Custom Auto-Rules

    @MainActor
    func testFolderWatchDetectsNewFilesSuppressesSelfExportsAndStopsCleanly() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        // Pre-existing file must NOT fire spurious watch events.
        let existing = dir.appendingPathComponent("old.png")
        try makePNGData(width: 32, height: 32).write(to: existing)

        let wfID = UUID()
        let rule = FlowFolderWatchRule(
            isEnabled: true,
            directoryPath: dir.path,
            workflowID: wfID,
            allowedExtensions: ["png"],
            triggerMode: .confirmToast
        )

        let watcher = await MainActor.run { FlowFolderWatchService() }
        var received: [FlowFolderWatchEvent] = []
        await MainActor.run {
            XCTAssertEqual(watcher.activeWatchCount, 0)
            watcher.onTrigger = { event in received.append(event) }
            watcher.updateRules([rule])
            XCTAssertEqual(watcher.activeWatchCount, 1)
        }

        // Self-exported file must be suppressed to prevent infinite feedback loops.
        let selfExported = dir.appendingPathComponent("exported_by_weave.png")
        await MainActor.run {
            watcher.recordInternalExports([selfExported])
        }
        try makePNGData(width: 32, height: 32).write(to: selfExported)
        await watcher.processCandidatePaths([selfExported.path], forRuleID: rule.id)
        XCTAssertTrue(received.isEmpty, "Self-exported file must never re-trigger folder watch")

        // Non-matching extension & temporary browser download must be ignored.
        let ignoredPDF = dir.appendingPathComponent("doc.pdf")
        let ignoredTemp = dir.appendingPathComponent("image.png.crdownload")
        try Data("pdf".utf8).write(to: ignoredPDF)
        try Data("part".utf8).write(to: ignoredTemp)
        await watcher.processCandidatePaths([ignoredPDF.path, ignoredTemp.path], forRuleID: rule.id)
        XCTAssertTrue(received.isEmpty)

        // Newly added matching PNG triggers confirmToast event with exact URL (non-destructive).
        let freshPNG = dir.appendingPathComponent("fresh_capture.png")
        try makePNGData(width: 48, height: 48).write(to: freshPNG)
        await watcher.processCandidatePaths([freshPNG.path], forRuleID: rule.id)
        XCTAssertEqual(received.count, 1)
        XCTAssertEqual(received.first?.workflowID, wfID)
        XCTAssertEqual(received.first?.triggerMode, .confirmToast)
        XCTAssertEqual(received.first?.fileURLs.map(\.lastPathComponent), ["fresh_capture.png"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: freshPNG.path))

        // Pause tears down active streams immediately (0% idle overhead under Mist Shield / Safe Mode).
        await MainActor.run {
            watcher.setPaused(true)
            XCTAssertEqual(watcher.activeWatchCount, 0)
            watcher.stopAll()
        }
    }

    func testCustomAutoRulesTakePrecedenceAndPersistBackwardCompatibly() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let targetWF = SerialWorkflowDefinition(
            name: "Invoice Flow",
            steps: [WorkflowStepTemplate.deliverOutput.makeDefaultStep()]
        )
        let customRule = CustomFlowRule(
            name: "Invoice PDFs",
            isEnabled: true,
            assetKind: .file,
            minItemCount: 1,
            titleContains: "invoice",
            targetWorkflowID: targetWF.id
        )
        let asset = WeaveAsset(
            id: UUID(),
            kind: .file,
            scopes: [.deskResident],
            payloadLocation: .externalReference(bookmarkData: Data(), lastKnownPath: "/tmp/invoice_dec.pdf"),
            contentFingerprint: "fp-inv",
            sourceBundleID: nil,
            isPinned: false,
            sourceAvailability: .available,
            byteCount: 1024,
            createdAt: Date(),
            updatedAt: Date()
        )

        let suggestion = FlowRuleSuggestor.evaluate(
            newlyIngestedAssets: [asset],
            enabled: true,
            customRules: [customRule],
            workflows: [targetWF]
        )
        XCTAssertEqual(suggestion?.targetWorkflowID, targetWF.id)
        XCTAssertEqual(suggestion?.customTitle, "Invoice PDFs")

        // Verify legacy Phase 1 JSON without Phase 2 keys decodes cleanly.
        let legacyJSON = #"{"workflows":[],"runHistory":[]}"#
        let decoded = try JSONDecoder().decode(PersistedWorkflowState.self, from: Data(legacyJSON.utf8))
        XCTAssertFalse(decoded.workflows.isEmpty)
        XCTAssertTrue(decoded.folderWatchRules.isEmpty)
        XCTAssertTrue(decoded.customAutoRules.isEmpty)
        XCTAssertTrue(decoded.workspaceProfileBindings.isEmpty)
    }

    // MARK: - FLOW-P2-05: Workspace Profiles Linkage

    @MainActor
    func testWorkspaceProfileSwitchesIslandDropAndMenuBarFlowsLosslessly() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let (orchestrator, _) = try makeOrchestrator(dir: dir)

        let codingWF = SerialWorkflowDefinition(
            name: "Log Redact",
            steps: [WorkflowStepTemplate.cleanText.makeDefaultStep()],
            isPinnedToIslandDrop: false,
            workspaceProfileIDs: ["coding"]
        )
        let visualWF = SerialWorkflowDefinition(
            name: "Gallery Frame",
            steps: [WorkflowStepTemplate.captureGalleryFrame.makeDefaultStep()],
            isPinnedToIslandDrop: false,
            workspaceProfileIDs: ["visualCapture"]
        )
        let globalWF = SerialWorkflowDefinition(
            name: "Global Quick",
            steps: [WorkflowStepTemplate.deliverOutput.makeDefaultStep()],
            isPinnedToIslandDrop: true
        )

        await MainActor.run {
            orchestrator.saveWorkflow(globalWF)
            orchestrator.saveWorkflow(codingWF)
            orchestrator.saveWorkflow(visualWF)

            // Default (allRound / nil) uses global Island pin.
            orchestrator.setActiveWorkspaceProfile("allRound")
            XCTAssertEqual(orchestrator.pinnedIslandDropWorkflows.map(\.id), [globalWF.id])

            // Switching to coding swaps Island Drop & Menu Bar flows to coding-linked workflow.
            orchestrator.setActiveWorkspaceProfile("coding")
            XCTAssertEqual(orchestrator.pinnedIslandDropWorkflows.map(\.id), [codingWF.id])
            XCTAssertEqual(orchestrator.menuBarQuickWorkflows.map(\.id), [codingWF.id])

            // Switching to visualCapture swaps to visual-linked workflow.
            orchestrator.setActiveWorkspaceProfile("visualCapture")
            XCTAssertEqual(orchestrator.pinnedIslandDropWorkflows.map(\.id), [visualWF.id])

            // Explicit per-profile binding overrides workflow tags.
            orchestrator.setWorkspaceProfileBinding(
                WorkspaceProfileFlowBinding(islandDropWorkflowIDs: [globalWF.id, visualWF.id], menuBarWorkflowIDs: [visualWF.id]),
                forProfileID: "visualCapture"
            )
            XCTAssertEqual(orchestrator.pinnedIslandDropWorkflows.map(\.id), [globalWF.id, visualWF.id])

            // Returning to allRound restores global pin losslessly.
            orchestrator.setActiveWorkspaceProfile("allRound")
            XCTAssertEqual(orchestrator.pinnedIslandDropWorkflows.map(\.id), [globalWF.id])
        }
    }

    // MARK: - JUI-15: New Phase 2 Jade Icons Headless Optical & Motion Verification

    func testPhase2JadeIconsMeetCenteringHeadroomMotionAndUniquenessInvariants() {
        let builtInIcons = WorkflowStepTemplate.builtInTemplates.map(\.iconName)
        XCTAssertEqual(Set(builtInIcons).count, builtInIcons.count, "Every built-in Flow template must use a unique JadeIconName")
        for iconID in builtInIcons {
            XCTAssertNotNil(JadeIconName(rawValue: iconID), "Unregistered JadeIconName: \(iconID)")
        }

        let newIcons: [JadeIconName] = [.flowBranch, .flowFork, .folderWatch]
        for icon in newIcons {
            XCTAssertFalse(icon.displayName.isEmpty)
            XCTAssertFalse(icon.artifactMotif.isEmpty)
            let metrics = JadeIconScene.motionMetrics(for: icon)
            XCTAssertFalse(metrics.restBounds.isEmpty, "\(icon.rawValue) restBounds empty")
            XCTAssertTrue(metrics.hasMeasurableMotion, "\(icon.rawValue) must animate noticeably on hover")
            XCTAssertEqual(metrics.restBounds.midX, 15.5, accuracy: 1.2, "\(icon.rawValue) midX off-center")
            XCTAssertEqual(metrics.restBounds.midY, 12.5, accuracy: 1.05, "\(icon.rawValue) midY off-center")
            XCTAssertGreaterThanOrEqual(metrics.unionBounds.minX, 15.5 - 18.1, "\(icon.rawValue) clips left")
            XCTAssertLessThanOrEqual(metrics.unionBounds.maxX, 15.5 + 18.1, "\(icon.rawValue) clips right")
            XCTAssertGreaterThanOrEqual(metrics.unionBounds.minY, 12.5 - 18.1, "\(icon.rawValue) clips top")
            XCTAssertLessThanOrEqual(metrics.unionBounds.maxY, 12.5 + 18.1, "\(icon.rawValue) clips bottom")
        }
    }

    func testWorkflowPersistenceStoreQuarantinesCorruptFileAndRecoversCleanly() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("wp-workflow-corrupt-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }

        let fileURL = dir.appendingPathComponent("workflows.json")
        let corruptPayload = Data("{not valid json!!!".utf8)
        try corruptPayload.write(to: fileURL)

        let store = WorkflowPersistenceStore(mode: .persistent(fileURL: fileURL))
        XCTAssertTrue(store.didRecoverFromCorruptFile)
        XCTAssertEqual(store.current.workflows.map(\.id), PersistedWorkflowState().workflows.map(\.id))

        let quarantineURL = dir.appendingPathComponent("workflows.json.corrupt")
        XCTAssertTrue(fm.fileExists(atPath: quarantineURL.path))
        XCTAssertEqual(try Data(contentsOf: quarantineURL), corruptPayload)

        let freshWorkflow = SerialWorkflowDefinition(
            name: "Recovered Flow",
            steps: [WorkflowStepTemplate.cleanText.makeDefaultStep()]
        )
        try store.save(PersistedWorkflowState(workflows: [freshWorkflow]))
        let reloaded = WorkflowPersistenceStore(mode: .persistent(fileURL: fileURL))
        XCTAssertFalse(reloaded.didRecoverFromCorruptFile)
        XCTAssertEqual(reloaded.current.workflows.map(\.id), [freshWorkflow.id])
    }
}
