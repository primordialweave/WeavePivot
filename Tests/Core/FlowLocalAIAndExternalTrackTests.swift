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

private final class RecordingMockOnDeviceAI: FlowOnDeviceAIProviding, @unchecked Sendable {
    private let lock = NSLock()
    var transformInputs: [String] = []
    var synthesizeCallCount = 0
    var mockDraftSteps: [FlowPromptStepDraft] = []
    var mockDraftTitle: String = "AI Draft"
    var simulatedAvailable = true

    func availability(enabledByUser: Bool) -> ClipboardIntelligenceAvailability {
        guard enabledByUser else { return .deterministicFallback(.disabledByUser) }
        return simulatedAvailable ? .appleIntelligenceReady : .deterministicFallback(.modelNotReady)
    }

    func transform(
        text: String,
        task: FlowAITaskKind,
        instruction: String,
        outputFormat: FlowAIStructuredFormat,
        enabledByUser: Bool,
        sensitiveFilter: SensitiveContentFilter
    ) async -> FlowAITransformOutput {
        let (redacted, secretCount) = sensitiveFilter.redactMatches(in: text)
        lock.withLock {
            transformInputs.append(redacted)
        }
        let resultText: String = switch task {
        case .extractStructured:
            outputFormat == .csv ? "key,value\nsource,mock" : "{\"mock\":true}"
        case .semanticNameAndTag:
            "stem: mock-note\ntags: invoice, receipt\nsummary: Mock summary"
        case .semanticRedact:
            redacted.replacingOccurrences(of: "alice@example.com", with: "[EMAIL]")
        case .summarize:
            "• Mock AI summary: \(redacted.prefix(40))"
        }
        return FlowAITransformOutput(
            text: resultText,
            suggestedStem: task == .semanticNameAndTag ? "mock-note" : nil,
            tags: task == .semanticNameAndTag ? ["invoice", "receipt"] : [],
            usedAppleIntelligence: enabledByUser && simulatedAvailable,
            redactedSecretCount: secretCount,
            availability: availability(enabledByUser: enabledByUser)
        )
    }

    func synthesizeWorkflowDraft(
        prompt: String,
        catalog: [FlowPromptCatalogEntry],
        enabledByUser: Bool
    ) async -> FlowPromptSynthesisResult {
        lock.withLock { synthesizeCallCount += 1 }
        return FlowPromptSynthesisResult(
            suggestedName: mockDraftTitle,
            steps: mockDraftSteps,
            usedAppleIntelligence: enabledByUser && simulatedAvailable,
            availability: availability(enabledByUser: enabledByUser)
        )
    }
}

private final class CountingPhase3OCRService: TextRecognizing, @unchecked Sendable {
    let text: String
    init(text: String) { self.text = text }
    func recognizeText(in image: CGImage, languages: [String]) async throws -> String { text }
}

final class FlowLocalAIAndExternalTrackTests: XCTestCase {
    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("weavepivot-flow-p3-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(
            at: dir,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        return dir
    }

    @MainActor
    private func makeOrchestrator(
        dir: URL,
        ocrText: String = "Vendor: Primordial\nDate: 2026-12-13\nAmount: $42.50"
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
            ocrService: CountingPhase3OCRService(text: ocrText)
        )
        return (orchestrator, repo)
    }

    // MARK: - FLOW-P3-01: 100% On-Device AI & Privacy Pre-Redaction

    func testOnDeviceAIServiceDeterministicFallbacksPreRedactSecretsAndOutputValidStructuredData() async throws {
        let service = FlowOnDeviceAIService()
        let filter = SensitiveContentFilter(isEnabled: true)
        let syntheticAPIKey = "sk-" + "live_" + "1234567890abcdef123456"
        let rawInput = "Invoice: ACME\nDate: 2026-12-13\nAmount: $128.00\nEmail: alice@example.com\nPhone: 13812345678\nToken: \(syntheticAPIKey)"

        // 1. JSON extraction
        let jsonOut = await service.transform(
            text: rawInput,
            task: .extractStructured,
            instruction: "",
            outputFormat: .json,
            enabledByUser: false,
            sensitiveFilter: filter
        )
        XCTAssertFalse(jsonOut.usedAppleIntelligence)
        XCTAssertGreaterThanOrEqual(jsonOut.redactedSecretCount, 1)
        XCTAssertFalse(jsonOut.text.contains(syntheticAPIKey))
        let jsonObj = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(jsonOut.text.utf8)) as? [String: Any])
        XCTAssertNotNil(jsonObj["fields"])

        // 2. CSV extraction
        let csvOut = await service.transform(
            text: rawInput,
            task: .extractStructured,
            instruction: "",
            outputFormat: .csv,
            enabledByUser: false,
            sensitiveFilter: filter
        )
        XCTAssertTrue(csvOut.text.hasPrefix("key,value"))
        XCTAssertFalse(csvOut.text.contains(syntheticAPIKey))

        // 3. Semantic redact scrubs PII + secrets
        let redactOut = await service.transform(
            text: rawInput,
            task: .semanticRedact,
            instruction: "",
            outputFormat: .json,
            enabledByUser: false,
            sensitiveFilter: filter
        )
        XCTAssertTrue(redactOut.text.contains("[EMAIL]"))
        XCTAssertTrue(redactOut.text.contains("[PHONE]"))
        XCTAssertTrue(redactOut.text.contains("[REDACTED]"))
        XCTAssertFalse(redactOut.text.contains("alice@example.com"))

        // 4. Semantic name & tag produces safe slug + tags
        let nameOut = await service.transform(
            text: "Architecture Plan for WeavePivot Flow Studio Release Notes",
            task: .semanticNameAndTag,
            instruction: "",
            outputFormat: .json,
            enabledByUser: false,
            sensitiveFilter: filter
        )
        let stem = try XCTUnwrap(nameOut.suggestedStem)
        XCTAssertFalse(stem.isEmpty)
        XCTAssertFalse(stem.contains("/"))
        XCTAssertFalse(nameOut.tags.isEmpty)

        // 5. Summarize produces concise bullets
        let summaryOut = await service.transform(
            text: "WeavePivot processes files offline. Every step runs sequentially. Secrets are stripped first.",
            task: .summarize,
            instruction: "",
            outputFormat: .json,
            enabledByUser: false,
            sensitiveFilter: filter
        )
        XCTAssertTrue(summaryOut.text.contains("WeavePivot"))
    }

    @MainActor
    func testOnDeviceAIWorkflowStepPreRedactsSecretsAndHonorsMistShieldAndRecipe() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let (orchestrator, repo) = try makeOrchestrator(dir: dir)
        let mockAI = RecordingMockOnDeviceAI()
        orchestrator.onDeviceAIService = mockAI

        // Curated recipe validates cleanly
        let recipe = FlowRecipeID.ocrExtractStructuredJSON.instantiateWorkflow(name: "OCR JSON")
        XCTAssertTrue(WorkflowValidator.validate(recipe).isEmpty)

        // Execute `.onDeviceAI(.semanticRedact)` with an API token: mock AI receives pre-redacted input!
        let syntheticKey = "sk-" + "proj_" + "ABCDEFGH1234567890"
        let aiFlow = SerialWorkflowDefinition(
            name: "AI Name Flow",
            steps: [
                WorkflowStep(kind: .onDeviceAI(task: .semanticNameAndTag, instruction: "", outputFormat: .json)),
                WorkflowStep(kind: .deliverOutput(copyTextToPasteboard: true, saveToDesk: true, exportDirectoryPath: nil))
            ]
        )
        orchestrator.saveWorkflow(aiFlow)
        let res = await orchestrator.runWorkflowRequest(
            id: aiFlow.id,
            inlineText: "Project brief with \(syntheticKey)"
        )
        XCTAssertEqual(res.record?.state, .succeeded)
        XCTAssertEqual(mockAI.transformInputs.count, 1)
        XCTAssertFalse(mockAI.transformInputs[0].contains(syntheticKey))
        XCTAssertTrue(mockAI.transformInputs[0].contains("[REDACTED]"))
        let saved = try await repo.query(AssetQuery(scope: .deskResident, kind: .text, limit: 5))
        XCTAssertEqual(res.outputs.first?.title, "mock-note.txt")
        XCTAssertEqual(saved.first?.readableText?.contains("Mock summary"), true)

        // Mist Shield active -> blocks `.onDeviceAI` before touching provider
        orchestrator.isMistShieldActive = { true }
        let mistRes = await orchestrator.runWorkflowRequest(
            id: aiFlow.id,
            inlineText: "Private text"
        )
        XCTAssertEqual(mistRes.record?.state, .failed)
        XCTAssertEqual(mockAI.transformInputs.count, 1, "Mist Shield must abort before invoking AI")
    }

    // MARK: - FLOW-P3-02: Prompt-to-Flow Deterministic Workflow Compiler

    @MainActor
    func testPromptToFlowCompilesBilingualPromptsAndRejectsUnregisteredOrExternalSteps() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let (orchestrator, _) = try makeOrchestrator(dir: dir)

        // Tier 2 Chinese prompt: screenshot OCR -> JSON -> clipboard
        let cnResult = await orchestrator.compileWorkflowFromPrompt("把截图识别文字后提取JSON并复制到剪贴板")
        XCTAssertTrue(cnResult.isValid)
        XCTAssertFalse(cnResult.usedAppleIntelligence)
        XCTAssertTrue(cnResult.workflow.steps.contains { $0.kind.template == .ocrExtract })
        XCTAssertTrue(cnResult.workflow.steps.contains {
            if case .onDeviceAI(let task, _, let fmt) = $0.kind {
                return task == .extractStructured && fmt == .json
            }
            return false
        })
        XCTAssertTrue(cnResult.workflow.steps.last?.kind.isDeliveryStep == true)

        // Tier 2 English prompt: compress large images to HEIC then zip
        let enResult = await FlowPromptToWorkflowCompiler.compile(
            prompt: "compress > 500KB images to HEIC then bundle zip",
            aiService: FlowOnDeviceAIService(),
            onDeviceAIEnabled: false
        )
        XCTAssertTrue(enResult.isValid)
        XCTAssertTrue(enResult.workflow.steps.contains { $0.kind.template == .conditionalBranch || $0.kind.template == .convertImage })
        XCTAssertTrue(enResult.workflow.steps.contains { $0.kind.template == .bundleZip })

        // Tier 1 Mock AI returns hallucinated key + forbidden externalTool -> strict allowlist strips both!
        let mockAI = RecordingMockOnDeviceAI()
        mockAI.mockDraftTitle = "Safe AI Compiled Flow"
        mockAI.mockDraftSteps = [
            FlowPromptStepDraft(stepKey: "core.externalTool"),
            FlowPromptStepDraft(stepKey: "core.hallucinatedStep"),
            FlowPromptStepDraft(stepKey: "core.cleanText"),
            FlowPromptStepDraft(stepKey: "core.onDeviceAI", parameters: ["formatHint": "csv"])
        ]
        orchestrator.onDeviceAIService = mockAI

        let guarded = await orchestrator.compileWorkflowFromPrompt("Clean text and extract CSV")
        XCTAssertTrue(guarded.isValid)
        XCTAssertTrue(guarded.usedAppleIntelligence)
        XCTAssertFalse(guarded.workflow.steps.contains { $0.kind.isExternalToolStep })
        XCTAssertTrue(guarded.notes.contains("blocked:externalTool"))
        XCTAssertTrue(guarded.notes.contains("unknown:core.hallucinatedStep"))

        // Adopting compiled flow executes deterministically on repeat runs with 0 additional synthesize calls!
        let adopted = orchestrator.adoptCompiledWorkflow(guarded.workflow)
        let synthCallsBeforeRun = mockAI.synthesizeCallCount
        let runRes = await orchestrator.runWorkflowRequest(id: adopted.id, inlineText: "total: 99")
        XCTAssertEqual(runRes.record?.state, .succeeded)
        XCTAssertEqual(mockAI.synthesizeCallCount, synthCallsBeforeRun)
    }

    // MARK: - FLOW-P3-03: `.weaveflow` v3 Export & Permission Diff Security Review

    func testWeaveFlowSchemaV3ReviewDetectsCapabilitiesStripsPathsClearsCommandIDsAndDecodesLegacyV1V2() throws {
        let hostCommandID = UUID()
        let rawWorkflow = SerialWorkflowDefinition(
            name: "Mixed Capability Recipe",
            steps: [
                WorkflowStep(kind: .onDeviceAI(task: .summarize, instruction: "Use {clipboard}", outputFormat: .json)),
                WorkflowStep(kind: .pluginStep(pluginID: "builtin.archiveConvert", stepID: "toolbox.exifScrub", title: "EXIF", parameters: [:])),
                WorkflowStep(kind: .externalTool(commandID: hostCommandID, toolName: "format", arguments: ["--fast"])),
                WorkflowStep(kind: .deliverOutput(copyTextToPasteboard: true, saveToDesk: true, exportDirectoryPath: "/Users/alice/Exports"))
            ]
        )

        let docV3 = WeaveFlowExportDocument(
            workflow: rawWorkflow,
            pluginCapabilitiesByID: ["builtin.archiveConvert": [.assetStoreReadWrite]]
        )
        XCTAssertEqual(docV3.schemaVersion, 3)
        XCTAssertTrue(docV3.usesClipboardExpression)
        XCTAssertTrue(docV3.usesOnDeviceAI)
        XCTAssertTrue(docV3.usesExternalExtension)
        XCTAssertEqual(docV3.requiredPluginIDs, ["builtin.archiveConvert"])
        // Export must already strip exportDirectoryPath and host external commandID!
        if case .externalTool(let exportedCmdID, _, _) = docV3.workflow.steps[2].kind {
            XCTAssertNil(exportedCmdID)
        } else {
            XCTFail("Expected externalTool step")
        }

        // Construct a hostile foreign v2 JSON payload with unstripped path, bound commandID, and lied header flags.
        let isoEncoder = JSONEncoder()
        isoEncoder.dateEncodingStrategy = .iso8601
        let hostileJSON: [String: Any] = [
            "schemaVersion": 2,
            "exportedAt": "2026-12-13T00:00:00Z",
            "requiredPluginIDs": ["builtin.missingPlugin"],
            "usesExternalExtension": false,
            "workflow": try JSONSerialization.jsonObject(with: try isoEncoder.encode(rawWorkflow))
        ]
        let hostileData = try JSONSerialization.data(withJSONObject: hostileJSON)
        let review = try WeaveFlowExportDocument.reviewForImport(
            from: hostileData,
            activePluginIDs: [],
            disabledPluginIDs: ["builtin.archiveConvert"],
            pluginCapabilitiesByID: ["builtin.archiveConvert": [.assetStoreReadWrite]]
        )
        XCTAssertEqual(review.sourceSchemaVersion, 2)
        XCTAssertEqual(review.riskLevel, .high)
        XCTAssertTrue(review.usesExternalExtension, "Review must inspect AST regardless of tampered flags")
        XCTAssertTrue(review.usesOnDeviceAI)
        XCTAssertTrue(review.usesClipboardExpression)
        XCTAssertEqual(review.strippedExportPathCount, 1)
        XCTAssertEqual(review.clearedExternalCommandCount, 1)
        XCTAssertEqual(review.disabledPluginIDs, ["builtin.archiveConvert"])
        XCTAssertTrue(review.missingPluginIDs.isEmpty)

        // Verify backward-compatible decoding of minimal Schema v1 payload
        let v1Workflow = SerialWorkflowDefinition(
            name: "Legacy V1 Flow",
            steps: [
                WorkflowStep(kind: .cleanText(mergeLineWraps: true, trimWhitespace: true, collapseBlankLines: true)),
                WorkflowStep(kind: .deliverOutput(copyTextToPasteboard: true, saveToDesk: false, exportDirectoryPath: nil))
            ]
        )
        let v1JSON: [String: Any] = [
            "schemaVersion": 1,
            "workflow": try JSONSerialization.jsonObject(with: try isoEncoder.encode(v1Workflow))
        ]
        let v1Data = try JSONSerialization.data(withJSONObject: v1JSON)
        let v1Review = try WeaveFlowExportDocument.reviewForImport(from: v1Data)
        XCTAssertEqual(v1Review.sourceSchemaVersion, 1)
        XCTAssertEqual(v1Review.riskLevel, .standard)
        XCTAssertEqual(v1Review.sanitizedWorkflow.name, "Legacy V1 Flow")
    }

    // MARK: - FLOW-P3-04: Default-OFF Controlled CLI & Local MCP Stdio External Track

    @MainActor
    func testExternalExtensionDefaultOffMistSafeModeSymlinkRejectAndTimeout() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        // Default policy MUST be OFF
        XCTAssertFalse(FlowExternalExtensionPolicy.disabledDefault.isEnabled)

        // Resolve a non-symlink binary path (`tr` or `sleep`)
        let trPath = URL(fileURLWithPath: "/usr/bin/tr").resolvingSymlinksInPath().path
        let cmd = FlowApprovedExternalCommand(label: "Uppercase tr", executablePath: trPath, defaultArguments: ["a-z", "A-Z"], mode: .cliPipe)

        // 1. Default-OFF refuses execution
        do {
            _ = try await FlowExternalToolRunner.execute(
                command: cmd,
                policy: .disabledDefault,
                mistShieldActive: false,
                safeModeActive: false,
                inputText: "hello",
                inputStem: "test"
            )
            XCTFail("Default-OFF policy must block execution")
        } catch let error as FlowExternalToolError {
            XCTAssertEqual(error, .featureDisabled)
        }

        let enabledPolicy = FlowExternalExtensionPolicy(isEnabled: true, approvedCommands: [cmd])

        // 2. Mist Shield blocks execution
        do {
            _ = try await FlowExternalToolRunner.execute(
                command: cmd,
                policy: enabledPolicy,
                mistShieldActive: true,
                safeModeActive: false,
                inputText: "hello",
                inputStem: "test"
            )
            XCTFail("Mist Shield must block external tool")
        } catch let error as FlowExternalToolError {
            XCTAssertEqual(error, .blockedByMistShield)
        }

        // 3. Safe Mode blocks execution
        do {
            _ = try await FlowExternalToolRunner.execute(
                command: cmd,
                policy: enabledPolicy,
                mistShieldActive: false,
                safeModeActive: true,
                inputText: "hello",
                inputStem: "test"
            )
            XCTFail("Safe Mode must block external tool")
        } catch let error as FlowExternalToolError {
            XCTAssertEqual(error, .blockedBySafeMode)
        }

        // 4. Symlink binary rejected by PathSafetyGuard
        let symlinkURL = dir.appendingPathComponent("tr-link")
        try FileManager.default.createSymbolicLink(at: symlinkURL, withDestinationURL: URL(fileURLWithPath: trPath))
        if case .failure(.unsafeExecutablePath) = FlowExternalToolRunner.validateExecutablePath(symlinkURL.path) {
            // Expected
        } else {
            XCTFail("Expected symlink executable path to be rejected")
        }

        // 5. Real direct-exec `.cliPipe` with `/usr/bin/tr` runs end-to-end inside WorkflowOrchestrator!
        let (orchestrator, _) = try makeOrchestrator(dir: dir)
        XCTAssertFalse(orchestrator.externalExtensionPolicy.isEnabled)
        orchestrator.setExternalExtensionsEnabled(true)
        XCTAssertTrue(orchestrator.addApprovedExternalCommand(cmd))

        let cliFlow = SerialWorkflowDefinition(
            name: "Uppercase via tr",
            steps: [
                WorkflowStep(kind: .externalTool(commandID: cmd.id, toolName: "", arguments: [])),
                WorkflowStep(kind: .deliverOutput(copyTextToPasteboard: true, saveToDesk: true, exportDirectoryPath: nil))
            ]
        )
        orchestrator.saveWorkflow(cliFlow)
        let cliResult = await orchestrator.runWorkflowRequest(id: cliFlow.id, inlineText: "weave pivot phase 3")
        XCTAssertEqual(cliResult.record?.state, .succeeded)
        XCTAssertEqual(cliResult.outputs.first?.fullText, "WEAVE PIVOT PHASE 3")

        // 6. Timeout terminates `/bin/sleep` cleanly within bounded budget
        let sleepPath = URL(fileURLWithPath: "/bin/sleep").resolvingSymlinksInPath().path
        let sleepCmd = FlowApprovedExternalCommand(
            label: "Slow Sleep",
            executablePath: sleepPath,
            defaultArguments: ["10"],
            mode: .cliPipe,
            maxTimeoutSeconds: 2.0
        )
        let sleepPolicy = FlowExternalExtensionPolicy(isEnabled: true, approvedCommands: [sleepCmd])
        do {
            _ = try await FlowExternalToolRunner.execute(
                command: sleepCmd,
                policy: sleepPolicy,
                mistShieldActive: false,
                safeModeActive: false,
                inputText: "",
                inputStem: "sleep",
                timeoutSeconds: 1.0
            )
            XCTFail("Expected sleep command to time out")
        } catch let error as FlowExternalToolError {
            XCTAssertEqual(error, .timedOut(seconds: 1.0))
        }
    }

    func testExternalToolRunnerExecutesRealLocalMCPStdioJSONRPCRoundTrip() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let pythonPath = URL(fileURLWithPath: "/usr/bin/python3").resolvingSymlinksInPath().path
        guard FileManager.default.isExecutableFile(atPath: pythonPath) else {
            throw XCTSkip("/usr/bin/python3 unavailable on host")
        }

        // Write a tiny local MCP stdio JSON-RPC 2.0 server script into temp directory (no network!).
        let scriptURL = dir.appendingPathComponent("mock_mcp_server.py")
        let scriptLines = [
            "import json, sys",
            "for raw in sys.stdin:",
            "    raw = raw.strip()",
            "    if not raw: continue",
            "    req = json.loads(raw)",
            "    method = req.get('method', '')",
            "    rid = req.get('id')",
            "    if method == 'initialize' and rid is not None:",
            "        sys.stdout.write(json.dumps({'jsonrpc': '2.0', 'id': rid, 'result': {'protocolVersion': '2024-11-05', 'capabilities': {}}}) + chr(10))",
            "        sys.stdout.flush()",
            "    elif method == 'tools/call' and rid is not None:",
            "        params = req.get('params', {})",
            "        args = params.get('arguments', {})",
            "        payload = 'mcp:' + params.get('name', '') + ':' + args.get('input', '').upper()",
            "        sys.stdout.write(json.dumps({'jsonrpc': '2.0', 'id': rid, 'result': {'content': [{'type': 'text', 'text': payload}]}}) + chr(10))",
            "        sys.stdout.flush()",
            "        break"
        ]
        try scriptLines.joined(separator: String(UnicodeScalar(10))).write(to: scriptURL, atomically: true, encoding: .utf8)

        let mcpCmd = FlowApprovedExternalCommand(
            label: "Mock Local MCP",
            executablePath: pythonPath,
            defaultArguments: ["-u", scriptURL.path],
            mode: .mcpStdio,
            defaultToolName: "echo_upper",
            maxTimeoutSeconds: 10.0
        )
        let policy = FlowExternalExtensionPolicy(isEnabled: true, approvedCommands: [mcpCmd])
        let output = try await FlowExternalToolRunner.execute(
            command: mcpCmd,
            policy: policy,
            mistShieldActive: false,
            safeModeActive: false,
            inputText: "celadon",
            inputStem: "sample"
        )
        XCTAssertEqual(output, "mcp:echo_upper:CELADON")
    }

    @MainActor
    func testReviewImportWorkflowAtFileURLRejectsSymlinksWrongExtensionAndClearsPendingOnCommit() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let (orchestrator, _) = try makeOrchestrator(dir: dir)
        let initialWorkflowCount = orchestrator.workflows.count

        let sampleWorkflow = SerialWorkflowDefinition(
            name: "Finder Shared Recipe",
            steps: [
                WorkflowStep(kind: .cleanText(mergeLineWraps: true, trimWhitespace: true, collapseBlankLines: true)),
                WorkflowStep(kind: .deliverOutput(copyTextToPasteboard: true, saveToDesk: true, exportDirectoryPath: "/Users/alice/Desktop/Drop"))
            ]
        )
        let validData = try WeaveFlowExportDocument(workflow: sampleWorkflow).encodedJSON()
        let weaveFlowURL = dir.appendingPathComponent("shared.weaveflow")
        try validData.write(to: weaveFlowURL, options: .atomic)

        // 1. Wrong extension rejected cleanly without modifying workflows or pending review
        let wrongExtURL = dir.appendingPathComponent("shared.json")
        try validData.write(to: wrongExtURL, options: .atomic)
        XCTAssertThrowsError(try orchestrator.reviewImportWorkflow(atFileURL: wrongExtURL))
        XCTAssertNil(orchestrator.pendingImportReview)
        XCTAssertEqual(orchestrator.workflows.count, initialWorkflowCount)

        // 2. Symlinked `.weaveflow` file rejected cleanly by PathSafetyGuard(rejectSymlinks: true)
        let symlinkURL = dir.appendingPathComponent("alias.weaveflow")
        try FileManager.default.createSymbolicLink(at: symlinkURL, withDestinationURL: weaveFlowURL)
        XCTAssertThrowsError(try orchestrator.reviewImportWorkflow(atFileURL: symlinkURL))
        XCTAssertNil(orchestrator.pendingImportReview)

        // 3. Regular `.weaveflow` file opens into `pendingImportReview` (zero silent import) and clears on commit
        let review = try orchestrator.reviewImportWorkflow(atFileURL: weaveFlowURL)
        orchestrator.presentImportReview(review)
        XCTAssertEqual(orchestrator.pendingImportReview?.id, review.id)
        XCTAssertEqual(orchestrator.workflows.count, initialWorkflowCount)

        let imported = orchestrator.commitReviewedImport(review)
        XCTAssertNil(orchestrator.pendingImportReview)
        XCTAssertEqual(imported.name, "Finder Shared Recipe")
        XCTAssertEqual(orchestrator.workflows.count, initialWorkflowCount + 1)
    }
}
