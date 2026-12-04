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
    public let titleKey: String
    public let actionTitleKey: String

    public init(
        id: UUID = UUID(),
        assetIDs: [UUID],
        targetPreset: FlowPresetID,
        targetRecipe: FlowRecipeID? = nil,
        titleKey: String,
        actionTitleKey: String
    ) {
        self.id = id
        self.assetIDs = assetIDs
        self.targetPreset = targetPreset
        self.targetRecipe = targetRecipe ?? targetPreset.correspondingRecipeID
        self.titleKey = titleKey
        self.actionTitleKey = actionTitleKey
    }
}

/// Optional non-intrusive Desk rule trigger (`AUTO-01`, V0.3 Could).
/// Pure evaluator with zero focus theft, zero persistence, and immediate disable toggle.
public enum FlowRuleSuggestor {
    public static func evaluate(newlyIngestedAssets assets: [WeaveAsset], enabled: Bool) -> FlowRuleSuggestion? {
        guard enabled, !assets.isEmpty else { return nil }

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
