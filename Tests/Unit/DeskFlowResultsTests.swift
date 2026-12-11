import Foundation
import XCTest
@testable import WeaveDeskPlugin
@testable import WeaveDesignSystem
@testable import WeaveFlowEngine
@testable import WeaveKernelCore
@testable import WeavePluginKit

@MainActor
final class DeskFlowResultsTests: XCTestCase {
    private func repository() throws -> SQLiteAssetRepository {
        try SQLiteAssetRepository(mode: .memoryOnly, blobStore: ManagedBlobStore(mode: .memoryOnly))
    }

    private func textAsset(
        _ text: String, in repo: SQLiteAssetRepository, id: UUID = UUID(),
        scope: RetentionScope = .deskResident, pinned: Bool = false
    ) async throws -> WeaveAsset {
        try await repo.upsert(WeaveAsset(
            id: id, kind: .text, scopes: [scope], payloadLocation: .inlineText(text),
            contentFingerprint: "desk-run-test-\(id)", isPinned: pinned
        ))
    }

    func testSameWorkflowOpensExactOrderedRunAfterRestartAndDetectsRemovedOutput() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let mode = WorkflowPersistenceStore.Mode.persistent(fileURL: directory.appendingPathComponent("flow.json"))
        let repo = try repository()
        let flow = WorkflowOrchestrator(repository: repo, store: WorkflowPersistenceStore(mode: mode), taskEngine: TaskEngine())
        let definition = SerialWorkflowDefinition(name: "Ordered delivery", steps: [
            WorkflowStep(kind: .deliverOutput(copyTextToPasteboard: false, saveToDesk: true, exportDirectoryPath: nil))
        ])
        flow.saveWorkflow(definition)
        let first = try await textAsset("first test note", in: repo)
        let second = try await textAsset("pinned second test note", in: repo, pinned: true)
        let third = try await textAsset("third test note", in: repo)
        flow.stageInlineText("previous studio input")
        flow.stageOrderedAssets([third.id], from: .deskResident)
        XCTAssertNil(flow.stagedInlineText)
        let run = await flow.runWorkflowRequest(
            id: definition.id, assetScopes: [first.id: .deskResident, second.id: .deskResident],
            orderedAssetIDs: [first.id, second.id]
        )
        let firstRun = try XCTUnwrap(run.record)
        XCTAssertEqual(firstRun.inputAssetIDs, [first.id, second.id])
        XCTAssertEqual(run.committedAssets.map(\.readableText), [first.readableText, second.readableText])
        XCTAssertEqual(flow.stagedAssetIDs, [third.id])
        _ = await flow.runWorkflow(id: definition.id)
        let secondRun = try XCTUnwrap(flow.runHistory.first)
        XCTAssertNotEqual(firstRun.id, secondRun.id)
        XCTAssertEqual(secondRun.workflowID, firstRun.workflowID)
        _ = try await repo.remove(ids: [try XCTUnwrap(firstRun.outputAssetIDs.first)], from: .deskResident)

        let restored = WorkflowPersistenceStore(mode: mode).current.runHistory
        let presentation = DeskRunResultsPresentation()
        XCTAssertTrue(presentation.open(firstRun.id, history: restored, mistEnabled: false))
        let restoredFirst = try XCTUnwrap(presentation.record)
        let assets = try await DeskRunAssets.resolve(restoredFirst, in: repo)
        XCTAssertEqual(assets.originals.map(\.id), [first.id, second.id])
        XCTAssertEqual(assets.outputs.map(\.id), Array(firstRun.outputAssetIDs.dropFirst()))
        XCTAssertEqual(assets.removedOutputCount, 1)
        XCTAssertFalse(presentation.open(secondRun.id, history: restored, mistEnabled: true))
        XCTAssertNil(presentation.record)
        XCTAssertFalse(presentation.open(UUID(), history: restored, mistEnabled: false))
    }

    func testSkippedInputsSuccessfulCopyOnlyDeliveryAndFailedMissingInputAreDistinct() async throws {
        let repo = try repository()
        var copied: [String] = []
        let flow = WorkflowOrchestrator(
            repository: repo, store: WorkflowPersistenceStore(mode: .ephemeral), taskEngine: TaskEngine(),
            onWritePasteboardText: { copied.append($0) }
        )
        let definition = SerialWorkflowDefinition(name: "Text only", steps: [
            WorkflowStep(kind: .cleanText(mergeLineWraps: true, trimWhitespace: true, collapseBlankLines: true)),
            WorkflowStep(kind: .deliverOutput(copyTextToPasteboard: true, saveToDesk: false, exportDirectoryPath: nil))
        ])
        flow.saveWorkflow(definition)
        let note = try await textAsset("  test content  ", in: repo)
        let image = try await repo.upsert(WeaveAsset(
            kind: .image, scopes: [.deskResident], payloadLocation: .inlineText("fixture"),
            contentFingerprint: "desk-run-test-image"
        ))
        let receipt = await flow.runWorkflowRequest(
            id: definition.id, assetScopes: [note.id: .deskResident, image.id: .deskResident],
            orderedAssetIDs: [image.id, note.id]
        )
        let record = try XCTUnwrap(receipt.record)
        XCTAssertEqual(record.state, .succeeded)
        XCTAssertEqual(record.skippedItemCount, 1)
        // OCR cleanup preserves leading indentation while trimming trailing spaces.
        XCTAssertEqual(copied, ["  test content"])
        XCTAssertTrue(record.outputAssetIDs.isEmpty)
        let assets = try await DeskRunAssets.resolve(record, in: repo)
        XCTAssertEqual(assets.originals.map(\.id), [image.id, note.id])
        XCTAssertEqual(assets.removedOutputCount, 0)

        let absent = UUID()
        let failure = await flow.runWorkflowRequest(id: definition.id, assetScopes: [absent: .deskResident])
        let failed = try XCTUnwrap(failure.record)
        XCTAssertEqual(failed.state, .failed)
        XCTAssertNotEqual(failed.id, record.id)
        let missing = try await DeskRunAssets.resolve(failed, in: repo)
        XCTAssertEqual(missing.removedOriginalCount, 1)
    }

    func testClipboardAndLegacyOriginalIDsCannotExposeAnUnrelatedResident() async throws {
        let desk = try repository()
        let clipboard = try repository()
        let id = UUID()
        _ = try await textAsset("unrelated resident", in: desk, id: id)
        _ = try await textAsset("session fixture", in: clipboard, id: id, scope: .clipboardHistory)
        let flow = WorkflowOrchestrator(repository: desk, store: WorkflowPersistenceStore(mode: .ephemeral), taskEngine: TaskEngine())
        flow.clipboardInputRepository = { clipboard }
        let definition = SerialWorkflowDefinition(name: "Scoped delivery", steps: [
            WorkflowStep(kind: .deliverOutput(copyTextToPasteboard: false, saveToDesk: true, exportDirectoryPath: nil))
        ])
        flow.saveWorkflow(definition)
        let receipt = await flow.runWorkflowRequest(id: definition.id, assetScopes: [id: .clipboardHistory])
        var record = try XCTUnwrap(receipt.record)
        var assets = try await DeskRunAssets.resolve(record, in: desk)
        XCTAssertTrue(assets.originals.isEmpty)
        XCTAssertEqual(assets.otherSourceCount, 1)
        XCTAssertEqual(assets.outputs.compactMap(\.readableText), ["session fixture"])
        record.inputAssetScopes = nil
        assets = try await DeskRunAssets.resolve(record, in: desk)
        XCTAssertTrue(assets.originals.isEmpty)
        XCTAssertEqual(assets.otherSourceCount, 1)
    }

    func testDuplicateSelectionAcrossPublicEntrypointsAndOverlappingOutputIdentity() async throws {
        let desk = try repository()
        let note = try await textAsset("repeated selection", in: desk)
        let flow = WorkflowOrchestrator(repository: desk, store: WorkflowPersistenceStore(mode: .ephemeral), taskEngine: TaskEngine())
        let definition = SerialWorkflowDefinition(name: "Repeat", steps: [
            WorkflowStep(kind: .deliverOutput(copyTextToPasteboard: false, saveToDesk: true, exportDirectoryPath: nil))
        ])
        flow.saveWorkflow(definition)
        let repeated = [note.id, note.id]
        let savedOutputs = await flow.runWorkflow(id: definition.id, explicitAssetIDs: repeated, explicitScope: .deskResident)
        let adHocOutputs = await flow.runAdHocWorkflow(definition, explicitAssetIDs: repeated, explicitScope: .deskResident)
        XCTAssertEqual(savedOutputs.count, 1)
        XCTAssertEqual(adHocOutputs.count, 1)
        XCTAssertEqual(flow.runHistory.map(\.inputAssetIDs), [[note.id], [note.id]])

        var record = WorkflowRunRecord(
            workflowID: definition.id, workflowName: definition.name, state: .succeeded,
            inputAssetIDs: repeated, outputAssetIDs: repeated
        )
        record.inputAssetScopes = [note.id: .deskResident]
        let resolved = try await DeskRunAssets.resolve(record, in: desk)
        XCTAssertEqual(resolved.originals.map(\.id), [note.id])
        XCTAssertEqual(resolved.outputs.map(\.id), [note.id])
        XCTAssertEqual(resolved.removedOriginalCount, 0)
        XCTAssertEqual(resolved.removedOutputCount, 0)
    }

    func testDeskContextMenuRunsOrOpensTheSelectedBatchInCanvasOrder() async throws {
        let repo = try repository()
        let first = try await textAsset("first on canvas", in: repo)
        let second = try await textAsset("second on canvas", in: repo, pinned: true)
        let store = DeskStore(repository: repo, taskEngine: TaskEngine())
        await store.revealAssets(ids: [first.id, second.id])
        let flow = FlowQuickRunDescriptor(id: UUID(), name: "test workflow")
        var delivered: [UUID] = []
        var staged: [UUID] = []
        let hub = DeskHubView(
            store: store, localize: { $0 }, matchingFlowsForAssets: { assets in
                XCTAssertEqual(assets.map(\.id), [first.id, second.id])
                return [flow]
            },
            onSendOrderedAssetsToFlow: { staged = $0 },
            onRunFlowForOrderedAssets: { id, assets in
                XCTAssertEqual(id, flow.id)
                delivered = assets
            }
        )
        let entries = hub.assetMenuEntries(second)
        let actions = entries.flatMap { entry -> [JadeMenuEntry] in
            if case let .submenu(_, _, _, children) = entry.kind { return children }
            return []
        }
        for entry in actions where entry.id.hasPrefix("desk.flow.") {
            if case let .action(_, _, _, _, _, _, action) = entry.kind { action() }
        }
        XCTAssertEqual(delivered, [first.id, second.id])
        XCTAssertEqual(staged, [first.id, second.id])
    }
}
