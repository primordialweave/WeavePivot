import Foundation
import Observation
import WeaveFlowEngine
import WeaveKernelCore
import WeavePluginKit

/// Holds only the run explicitly opened by the user. The workflow history owns its lifetime.
@Observable @MainActor
public final class DeskRunResultsPresentation {
    public var record: WorkflowRunRecord?

    public init() {}

    /// Resolve by run identity, even when the same workflow has completed again.
    @discardableResult
    public func open(_ id: UUID, history: [WorkflowRunRecord], mistEnabled: Bool) -> Bool {
        record = mistEnabled ? nil : history.first { $0.id == id }
        return record != nil
    }
}

struct DeskRunAssets {
    var originals: [WeaveAsset]
    var outputs: [WeaveAsset]
    var removedOriginalCount: Int
    var removedOutputCount: Int
    var otherSourceCount: Int

    static func resolve(_ record: WorkflowRunRecord, in repository: SQLiteAssetRepository) async throws -> Self {
        // A clipboard session can reuse a UUID from a different repository. Old unscoped
        // records and sources outside Desk must not resolve to an unrelated resident.
        // Several transformed items can resolve to the same deduplicated Desk asset.
        // Preserve first appearance independently in each section (including unchanged outputs).
        func unique(_ ids: [UUID]) -> [UUID] {
            var seen: Set<UUID> = []
            return ids.filter { seen.insert($0).inserted }
        }
        let inputIDs = unique(record.inputAssetIDs)
        let outputIDs = unique(record.outputAssetIDs)
        let deskInputs = inputIDs.filter { record.inputAssetScopes?[$0] == .deskResident }
        let resolved = try await repository.assets(ids: deskInputs + outputIDs, in: .deskResident)
        let assets = Dictionary(uniqueKeysWithValues: resolved.map { ($0.id, $0) })
        let originals = deskInputs.compactMap { assets[$0] }
        let outputs = outputIDs.compactMap { assets[$0] }
        return Self(
            originals: originals,
            outputs: outputs,
            removedOriginalCount: deskInputs.count - originals.count,
            removedOutputCount: outputIDs.count - outputs.count,
            otherSourceCount: inputIDs.count - deskInputs.count
        )
    }
}
