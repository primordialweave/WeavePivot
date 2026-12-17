import Foundation
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif
#if canImport(WeaveKernelCore)
import WeaveKernelCore
#endif
#if canImport(WeaveServices)
import WeaveServices
#endif

public struct FlowRuleSuggestion: Equatable, Sendable, Identifiable {
    public let id: UUID
    public let assetIDs: [UUID]
    public let targetPreset: FlowPresetID
    public let targetRecipe: FlowRecipeID
    public let targetWorkflowID: UUID?
    public let customTitle: String?
    public let titleKey: String
    public let actionTitleKey: String

    public init(
        id: UUID = UUID(),
        assetIDs: [UUID],
        targetPreset: FlowPresetID,
        targetRecipe: FlowRecipeID? = nil,
        targetWorkflowID: UUID? = nil,
        customTitle: String? = nil,
        titleKey: String,
        actionTitleKey: String
    ) {
        self.id = id
        self.assetIDs = assetIDs
        self.targetPreset = targetPreset
        self.targetRecipe = targetRecipe ?? targetPreset.correspondingRecipeID
        self.targetWorkflowID = targetWorkflowID
        self.customTitle = customTitle
        self.titleKey = titleKey
        self.actionTitleKey = actionTitleKey
    }
}

/// Optional non-intrusive Desk rule trigger (`AUTO-01`, `FLOW-P2-04`).
/// Pure evaluator with zero focus theft, zero persistence, and immediate disable toggle.
/// Evaluates user-defined `CustomFlowRule`s before falling back to built-in heuristics.
public enum FlowRuleSuggestor {
    public static func evaluate(
        newlyIngestedAssets assets: [WeaveAsset],
        enabled: Bool,
        customRules: [CustomFlowRule] = [],
        workflows: [SerialWorkflowDefinition] = []
    ) -> FlowRuleSuggestion? {
        guard enabled, !assets.isEmpty else { return nil }

        // 1. User-defined custom rules take highest priority (`FLOW-P2-04`).
        let validWorkflowIDs = Set(workflows.map(\.id))
        for rule in customRules where rule.isEnabled {
            if !validWorkflowIDs.isEmpty && !validWorkflowIDs.contains(rule.targetWorkflowID) {
                continue
            }
            let needle = rule.titleContains.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let matched = assets.filter { asset in
                if let requiredKind = rule.assetKind, asset.kind != requiredKind {
                    return false
                }
                if !needle.isEmpty {
                    let candidate = "\(asset.defaultDisplayTitle) \(asset.defaultSearchableText)".lowercased()
                    if !candidate.contains(needle) {
                        return false
                    }
                }
                return true
            }
            if matched.count >= rule.minItemCount {
                return FlowRuleSuggestion(
                    assetIDs: matched.map(\.id),
                    targetPreset: .captureExtractClean,
                    targetRecipe: .ocrCleanCopy,
                    targetWorkflowID: rule.targetWorkflowID,
                    customTitle: rule.name,
                    titleKey: "auto.rule.customMatched",
                    actionTitleKey: "auto.rule.action.openFlow"
                )
            }
        }

        // 2. Built-in heuristic rules.
        let imageAssets = assets.filter { $0.kind == .image }
        if imageAssets.count >= 2 {
            return FlowRuleSuggestion(
                assetIDs: imageAssets.map(\.id),
                targetPreset: .batchConvertImages,
                titleKey: "auto.rule.multiImageConvert",
                actionTitleKey: "auto.rule.action.openFlow"
            )
        }

        if assets.count == 1, assets[0].kind == .image {
            return FlowRuleSuggestion(
                assetIDs: [assets[0].id],
                targetPreset: .captureExtractClean,
                titleKey: "auto.rule.singleImageOCR",
                actionTitleKey: "auto.rule.action.openFlow"
            )
        }

        if assets.count >= 3 {
            return FlowRuleSuggestion(
                assetIDs: assets.map(\.id),
                targetPreset: .bundleArchiveZip,
                titleKey: "auto.rule.multiItemZip",
                actionTitleKey: "auto.rule.action.openFlow"
            )
        }

        return nil
    }
}
