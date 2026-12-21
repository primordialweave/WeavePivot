import Foundation
import UniformTypeIdentifiers
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif
#if canImport(WeaveKernelCore)
import WeaveKernelCore
#endif
#if canImport(WeaveServices)
import WeaveServices
#endif

public enum OCRLanguageOption: String, CaseIterable, Codable, Sendable, Identifiable {
    case zhHans = "zh-Hans"
    case zhHant = "zh-Hant"
    case enUS = "en-US"
    case jaJP = "ja-JP"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .zhHans: "简体中文"
        case .zhHant: "繁體中文"
        case .enUS: "English"
        case .jaJP: "日本語"
        }
    }
}

public enum WorkflowFailurePolicy: String, CaseIterable, Codable, Sendable, Identifiable {
    case stopAndKeepCompleted
    case abortAndDiscardIntermediate

    public var id: String { rawValue }

    public var localizationKey: String {
        switch self {
        case .stopAndKeepCompleted: "flow.studio.policy.keepCompleted"
        case .abortAndDiscardIntermediate: "flow.studio.policy.discardIntermediate"
        }
    }
}

/// Per-item error handling policy inside batch pipeline steps (`ADR-023`, `FLOW-P1-02`).
public enum WorkflowItemErrorPolicy: String, CaseIterable, Codable, Sendable, Identifiable {
    case stopWorkflow
    case skipFailedItems

    public var id: String { rawValue }

    public var localizationKey: String {
        switch self {
        case .stopWorkflow: "flow.studio.itemPolicy.stop"
        case .skipFailedItems: "flow.studio.itemPolicy.skipFailed"
        }
    }
}

/// Explicit input source behavior when running a workflow without ad-hoc passed IDs (`ADR-023`, `FLOW-P1-02`).
/// Eliminates surprising silent 500-item Desk sweeps when clicking Run on an empty selection.
public enum WorkflowInputSourceMode: Codable, Sendable, Equatable, Hashable {
    /// Use explicitly staged/dropped/selected items; refuse to run with clear prompt if empty.
    case explicitOrSelected
    /// Pull the latest matching item from Clipboard history (strictly respects Mist Shield).
    case latestClipboard
    /// Pull up to `limit` most recent matching items from Weave Desk.
    case recentDesk(limit: Int)

    public var localizationKey: String {
        switch self {
        case .explicitOrSelected: "flow.input.mode.explicit"
        case .latestClipboard: "flow.input.mode.clipboard"
        case .recentDesk: "flow.input.mode.recentDesk"
        }
    }

    public var pickerIndex: Int {
        switch self {
        case .explicitOrSelected: 0
        case .latestClipboard: 1
        case .recentDesk: 2
        }
    }

    public static func fromPickerIndex(_ index: Int, recentLimit: Int = 10) -> WorkflowInputSourceMode {
        switch index {
        case 1: .latestClipboard
        case 2: .recentDesk(limit: max(1, min(100, recentLimit)))
        default: .explicitOrSelected
        }
    }
}

public enum WorkflowStepTemplate: String, CaseIterable, Sendable, Identifiable {
    case filterItems
    case conditionalBranch
    case splitTee
    case ocrExtract
    case cleanText
    case translateText
    case onDeviceAI
    case convertImage
    case captureSmartRedact
    case captureGalleryFrame
    case captureStitchImages
    case captureExportPDF
    case renamePattern
    case bundleZip
    case deliverOutput
    case externalTool
    case pluginStep

    public var id: String { rawValue }

    /// Templates shown in the built-in operator catalog (plugin steps are merged dynamically).
    public static var builtInTemplates: [WorkflowStepTemplate] {
        allCases.filter { $0 != .pluginStep }
    }

    /// Flat non-control-flow templates allowed inside conditional or split branches (depth cap = 1).
    public static var nestedEligibleTemplates: [WorkflowStepTemplate] {
        builtInTemplates.filter { !$0.isControlFlow }
    }

    public var isControlFlow: Bool {
        self == .conditionalBranch || self == .splitTee
    }

    public var localizationKey: String {
        switch self {
        case .filterItems: "flow.step.kind.filterItems"
        case .conditionalBranch: "flow.step.kind.conditionalBranch"
        case .splitTee: "flow.step.kind.splitTee"
        case .ocrExtract: "flow.step.kind.ocrExtract"
        case .cleanText: "flow.step.kind.cleanText"
        case .translateText: "flow.step.kind.translateText"
        case .onDeviceAI: "flow.step.kind.onDeviceAI"
        case .convertImage: "flow.step.kind.convertImage"
        case .captureSmartRedact: "flow.step.kind.captureSmartRedact"
        case .captureGalleryFrame: "flow.step.kind.captureGalleryFrame"
        case .captureStitchImages: "flow.step.kind.captureStitchImages"
        case .captureExportPDF: "flow.step.kind.captureExportPDF"
        case .renamePattern: "flow.step.kind.renamePattern"
        case .bundleZip: "flow.step.kind.bundleZip"
        case .deliverOutput: "flow.step.kind.deliverOutput"
        case .externalTool: "flow.step.kind.externalTool"
        case .pluginStep: "flow.step.kind.pluginStep"
        }
    }

    public var category: FlowOperatorCategory {
        switch self {
        case .filterItems, .conditionalBranch, .splitTee, .renamePattern, .deliverOutput: .automation
        case .ocrExtract, .cleanText, .translateText, .onDeviceAI: .textClean
        case .convertImage, .captureSmartRedact, .captureGalleryFrame, .captureStitchImages: .imageMedia
        case .captureExportPDF, .bundleZip: .document
        case .pluginStep, .externalTool: .plugin
        }
    }

    public var iconName: String {
        switch self {
        case .filterItems: "sortFilter"
        case .conditionalBranch: "flowBranch"
        case .splitTee: "flowFork"
        case .ocrExtract: "ocr"
        case .cleanText: "textClean"
        case .translateText: "translateText"
        case .onDeviceAI: "aiSpark"
        case .convertImage: "convert"
        case .captureSmartRedact: "mosaic"
        case .captureGalleryFrame: "galleryFrame"
        case .captureStitchImages: "imageStitch"
        case .captureExportPDF: "filePDF"
        case .renamePattern: "batchRename"
        case .bundleZip: "archive"
        case .deliverOutput: "export"
        case .externalTool: "terminalBridge"
        case .pluginStep: "plugins"
        }
    }

    public var keywords: String {
        switch self {
        case .filterItems: "filter screen kind size shaixuan guolv 筛选 过滤"
        case .conditionalBranch: "if condition branch route switch tiaojian fenzhi luyou 条件 滤网 分支 路由"
        case .splitTee: "split tee fork parallel dual broadcast fenliu duolu bingxing 分流 多路 并行 双路"
        case .ocrExtract: "ocr vision text recognize shizi 识字 提取文字"
        case .cleanText: "clean text line wrap trim qingxi wenben 清洗 换行"
        case .translateText: "translate bilingual offline language fanyi yiwen 翻译 译文 双语 语言"
        case .onDeviceAI: "ai intelligence summarize extract json csv tag rename redact llm offline 端侧 智能 摘要 提取 脱敏 命名"
        case .convertImage: "convert image png jpeg heic resize zhuanhuan tupian 图片转换 压缩"
        case .captureSmartRedact: "redact mosaic privacy mask tuomin damai 脱敏 打码 马赛克"
        case .captureGalleryFrame: "frame song celadon backdrop zhuangbiao 宋瓷 装裱 画框"
        case .captureStitchImages: "stitch combine long image pinjie changtu 拼接 长图"
        case .captureExportPDF: "pdf export multi page daochu 导出PDF"
        case .renamePattern: "rename template filename chongmingming 重命名"
        case .bundleZip: "zip archive bundle compress dabao yasuo 打包 压缩"
        case .deliverOutput: "deliver export save desk pasteboard jiaofu shuchu 交付 导出 复制"
        case .externalTool: "cli shell mcp tool command external script 终端 外部 工具 命令 脚本"
        case .pluginStep: "plugin extension chajian 插件"
        }
    }

    public var acceptedInputKinds: Set<AssetKind> {
        switch self {
        case .ocrExtract, .convertImage, .captureSmartRedact, .captureGalleryFrame, .captureStitchImages, .captureExportPDF:
            [.image]
        case .cleanText, .translateText, .onDeviceAI:
            [.text]
        case .filterItems, .conditionalBranch, .splitTee, .renamePattern, .bundleZip, .deliverOutput, .externalTool, .pluginStep:
            Set(AssetKind.allCases)
        }
    }

    public func makeDefaultStep(timeoutSeconds: Double = 30.0) -> WorkflowStep {
        let clampedTimeout = max(5.0, min(300.0, timeoutSeconds))
        let kind: WorkflowStepKind = switch self {
        case .filterItems:
            .filterItems(allowedKinds: [.image, .text, .file, .link], minKB: nil, maxKB: nil, nameContains: "")
        case .conditionalBranch:
            .conditionalBranch(
                condition: .byteSizeAtLeastKB(500),
                thenSteps: [
                    WorkflowStep(
                        timeoutSeconds: clampedTimeout,
                        kind: .convertImage(format: .heic, compressionQuality: 0.82, maxPixelDimension: 1920, stripMetadata: true)
                    )
                ],
                elseSteps: [],
                elsePassthrough: true
            )
        case .splitTee:
            .splitTee(
                primarySteps: [
                    WorkflowStep(
                        timeoutSeconds: clampedTimeout,
                        kind: .ocrExtract(languages: [.zhHans, .enUS], cleanLineWraps: true)
                    ),
                    WorkflowStep(
                        timeoutSeconds: min(clampedTimeout, 15),
                        kind: .deliverOutput(copyTextToPasteboard: true, saveToDesk: false, exportDirectoryPath: nil)
                    )
                ],
                secondarySteps: [
                    WorkflowStep(
                        timeoutSeconds: clampedTimeout,
                        kind: .captureSmartRedact(styleRaw: "secureMosaic", includeFaces: true)
                    ),
                    WorkflowStep(
                        timeoutSeconds: min(clampedTimeout, 15),
                        kind: .deliverOutput(copyTextToPasteboard: false, saveToDesk: true, exportDirectoryPath: nil)
                    )
                ]
            )
        case .ocrExtract:
            .ocrExtract(languages: [.zhHans, .enUS], cleanLineWraps: true)
        case .cleanText:
            .cleanText(mergeLineWraps: true, trimWhitespace: true, collapseBlankLines: true)
        case .translateText:
            .translateText(sourceLanguage: "auto", targetLanguage: "auto", outputMode: .translatedOnly)
        case .onDeviceAI:
            .onDeviceAI(task: .summarize, instruction: "", outputFormat: .json)
        case .convertImage:
            .convertImage(format: .png, compressionQuality: 0.85, maxPixelDimension: 1920, stripMetadata: false)
        case .captureSmartRedact:
            .captureSmartRedact(styleRaw: "secureMosaic", includeFaces: true)
        case .captureGalleryFrame:
            .captureGalleryFrame(
                backdropRaw: "songCeladon",
                aspectRaw: "auto",
                chromeRaw: "minimalMacOS",
                autoBalance: true,
                sealEnabled: false
            )
        case .captureStitchImages:
            .captureStitchImages(axis: .vertical, spacing: 16)
        case .captureExportPDF:
            .captureExportPDF(documentBaseName: "WeavePivot-Captures")
        case .renamePattern:
            .renamePattern(template: "weave_{date}_{index}")
        case .bundleZip:
            .bundleZip(archiveBaseName: "WeavePivot-Workflow")
        case .deliverOutput:
            .deliverOutput(copyTextToPasteboard: false, saveToDesk: true, exportDirectoryPath: nil)
        case .externalTool:
            .externalTool(commandID: nil, toolName: "", arguments: [])
        case .pluginStep:
            .pluginStep(pluginID: "", stepID: "", title: "", parameters: [:])
        }
        return WorkflowStep(isEnabled: true, timeoutSeconds: clampedTimeout, kind: kind)
    }
}

/// Identifies a specific child lane inside a `.conditionalBranch` or `.splitTee` container (`FLOW-P2-01`, `FLOW-P2-02`).
public enum WorkflowBranchLane: String, CaseIterable, Codable, Sendable, Equatable, Hashable {
    case thenBranch
    case elseBranch
    case splitPrimary
    case splitSecondary
}

/// Predicate evaluated by `.conditionalBranch` (`FLOW-P2-01`) to route items across branches.
public enum WorkflowCondition: Codable, Sendable, Equatable {
    case assetKindIs(AssetKind)
    case byteSizeAtLeastKB(Int)
    case byteSizeAtMostKB(Int)
    case imageWidthAtLeast(Int)
    case imageHeightAtLeast(Int)
    case filenameMatchesRegex(String)
    case textContainsKeyword(String, caseSensitive: Bool)
    case itemCountAtLeast(Int)

    public enum Kind: String, CaseIterable, Sendable, Identifiable {
        case assetKindIs
        case byteSizeAtLeastKB
        case byteSizeAtMostKB
        case imageWidthAtLeast
        case imageHeightAtLeast
        case filenameMatchesRegex
        case textContainsKeyword
        case itemCountAtLeast

        public var id: String { rawValue }

        public var localizationKey: String {
            switch self {
            case .assetKindIs: "flow.condition.assetKind"
            case .byteSizeAtLeastKB: "flow.condition.sizeAtLeast"
            case .byteSizeAtMostKB: "flow.condition.sizeAtMost"
            case .imageWidthAtLeast: "flow.condition.imageWidth"
            case .imageHeightAtLeast: "flow.condition.imageHeight"
            case .filenameMatchesRegex: "flow.condition.filenameRegex"
            case .textContainsKeyword: "flow.condition.textKeyword"
            case .itemCountAtLeast: "flow.condition.itemCount"
            }
        }

        public func makeDefault() -> WorkflowCondition {
            switch self {
            case .assetKindIs: .assetKindIs(.image)
            case .byteSizeAtLeastKB: .byteSizeAtLeastKB(500)
            case .byteSizeAtMostKB: .byteSizeAtMostKB(500)
            case .imageWidthAtLeast: .imageWidthAtLeast(1200)
            case .imageHeightAtLeast: .imageHeightAtLeast(1200)
            case .filenameMatchesRegex: .filenameMatchesRegex("^screenshot.*")
            case .textContainsKeyword: .textContainsKeyword("TODO", caseSensitive: false)
            case .itemCountAtLeast: .itemCountAtLeast(2)
            }
        }
    }

    public var kind: Kind {
        switch self {
        case .assetKindIs: .assetKindIs
        case .byteSizeAtLeastKB: .byteSizeAtLeastKB
        case .byteSizeAtMostKB: .byteSizeAtMostKB
        case .imageWidthAtLeast: .imageWidthAtLeast
        case .imageHeightAtLeast: .imageHeightAtLeast
        case .filenameMatchesRegex: .filenameMatchesRegex
        case .textContainsKeyword: .textContainsKeyword
        case .itemCountAtLeast: .itemCountAtLeast
        }
    }

    public var isBatchLevel: Bool {
        if case .itemCountAtLeast = self { return true }
        return false
    }

    public var referencesClipboardExpression: Bool {
        switch self {
        case .filenameMatchesRegex(let pattern):
            return WorkflowExpressionEvaluator.referencesClipboard(in: pattern)
        case .textContainsKeyword(let keyword, _):
            return WorkflowExpressionEvaluator.referencesClipboard(in: keyword)
        default:
            return false
        }
    }
}

public enum WorkflowStepKind: Codable, Sendable, Equatable {
    case filterItems(allowedKinds: Set<AssetKind>, minKB: Int?, maxKB: Int?, nameContains: String)
    case conditionalBranch(condition: WorkflowCondition, thenSteps: [WorkflowStep], elseSteps: [WorkflowStep], elsePassthrough: Bool)
    case splitTee(primarySteps: [WorkflowStep], secondarySteps: [WorkflowStep])
    case ocrExtract(languages: [OCRLanguageOption], cleanLineWraps: Bool)
    case cleanText(mergeLineWraps: Bool, trimWhitespace: Bool, collapseBlankLines: Bool)
    case translateText(sourceLanguage: String, targetLanguage: String, outputMode: OfflineTranslationOutputMode, engineID: TranslationEngineID? = nil)
    case onDeviceAI(task: FlowAITaskKind, instruction: String, outputFormat: FlowAIStructuredFormat)
    case convertImage(format: ImageOutputFormat, compressionQuality: Double, maxPixelDimension: Int?, stripMetadata: Bool)
    case captureSmartRedact(styleRaw: String, includeFaces: Bool)
    case captureGalleryFrame(backdropRaw: String, aspectRaw: String, chromeRaw: String, autoBalance: Bool, sealEnabled: Bool)
    case captureStitchImages(axis: CaptureStitchAxis, spacing: Int)
    case captureExportPDF(documentBaseName: String)
    case renamePattern(template: String)
    case bundleZip(archiveBaseName: String)
    case deliverOutput(copyTextToPasteboard: Bool, saveToDesk: Bool, exportDirectoryPath: String?)
    case externalTool(commandID: UUID?, toolName: String, arguments: [String])
    case pluginStep(pluginID: String, stepID: String, title: String, parameters: [String: PluginSettingValue])

    public var template: WorkflowStepTemplate {
        switch self {
        case .filterItems: .filterItems
        case .conditionalBranch: .conditionalBranch
        case .splitTee: .splitTee
        case .ocrExtract: .ocrExtract
        case .cleanText: .cleanText
        case .translateText: .translateText
        case .onDeviceAI: .onDeviceAI
        case .convertImage: .convertImage
        case .captureSmartRedact: .captureSmartRedact
        case .captureGalleryFrame: .captureGalleryFrame
        case .captureStitchImages: .captureStitchImages
        case .captureExportPDF: .captureExportPDF
        case .renamePattern: .renamePattern
        case .bundleZip: .bundleZip
        case .deliverOutput: .deliverOutput
        case .externalTool: .externalTool
        case .pluginStep: .pluginStep
        }
    }

    public var isControlFlow: Bool {
        template.isControlFlow
    }

    public var requiredInputKind: AssetKind? {
        switch self {
        case .ocrExtract, .convertImage, .captureSmartRedact, .captureGalleryFrame, .captureStitchImages, .captureExportPDF: .image
        case .cleanText, .translateText, .onDeviceAI: .text
        case .filterItems, .conditionalBranch, .splitTee, .renamePattern, .bundleZip, .deliverOutput, .externalTool, .pluginStep: nil
        }
    }

    public func acceptedInputKinds(pluginSteps: [RegisteredPluginFlowStep] = []) -> Set<AssetKind> {
        switch self {
        case .ocrExtract, .convertImage, .captureSmartRedact, .captureGalleryFrame, .captureStitchImages, .captureExportPDF:
            return [.image]
        case .cleanText, .translateText, .onDeviceAI:
            return [.text]
        case .filterItems(let allowedKinds, _, _, _):
            return allowedKinds.isEmpty ? Set(AssetKind.allCases) : allowedKinds
        case .conditionalBranch(let condition, let thenSteps, let elseSteps, let elsePassthrough):
            let thenFirst = thenSteps.first(where: \.isEnabled)?.kind.acceptedInputKinds(pluginSteps: pluginSteps)
            let elseFirst = elseSteps.first(where: \.isEnabled)?.kind.acceptedInputKinds(pluginSteps: pluginSteps)
            if case .assetKindIs(let kind) = condition, elseFirst == nil, !elsePassthrough {
                return [kind]
            }
            if let t = thenFirst, let e = elseFirst {
                return t.union(e)
            }
            if elsePassthrough {
                return Set(AssetKind.allCases)
            }
            return thenFirst ?? elseFirst ?? Set(AssetKind.allCases)
        case .splitTee(let primarySteps, let secondarySteps):
            let pFirst = primarySteps.first(where: \.isEnabled)?.kind.acceptedInputKinds(pluginSteps: pluginSteps)
            let sFirst = secondarySteps.first(where: \.isEnabled)?.kind.acceptedInputKinds(pluginSteps: pluginSteps)
            if let p = pFirst, let s = sFirst {
                return p.union(s)
            }
            return pFirst ?? sFirst ?? Set(AssetKind.allCases)
        case .renamePattern, .bundleZip, .deliverOutput, .externalTool:
            return Set(AssetKind.allCases)
        case .pluginStep(let pluginID, let stepID, _, _):
            if let desc = pluginSteps.first(where: { $0.pluginID == pluginID && $0.descriptor.id == stepID })?.descriptor {
                return desc.acceptedInputKinds
            }
            return Set(AssetKind.allCases)
        }
    }

    public func outputKinds(
        given inputKinds: Set<AssetKind>,
        pluginSteps: [RegisteredPluginFlowStep] = []
    ) -> Set<AssetKind> {
        switch self {
        case .filterItems(let allowedKinds, _, _, _):
            let effective = allowedKinds.isEmpty ? Set(AssetKind.allCases) : allowedKinds
            let filtered = inputKinds.intersection(effective)
            return filtered.isEmpty ? effective : filtered
        case .conditionalBranch(let condition, let thenSteps, let elseSteps, let elsePassthrough):
            let thenInput: Set<AssetKind> = if case .assetKindIs(let kind) = condition { [kind] } else { inputKinds }
            let elseInput: Set<AssetKind> = {
                if case .assetKindIs(let kind) = condition {
                    let remaining = inputKinds.subtracting([kind])
                    return remaining.isEmpty ? inputKinds : remaining
                }
                return inputKinds
            }()
            let thenOut = Self.outputKinds(for: thenSteps, given: thenInput, pluginSteps: pluginSteps)
            let elseEnabled = elseSteps.filter(\.isEnabled)
            let elseOut: Set<AssetKind>
            if !elseEnabled.isEmpty {
                elseOut = Self.outputKinds(for: elseEnabled, given: elseInput, pluginSteps: pluginSteps)
            } else {
                elseOut = elsePassthrough ? elseInput : []
            }
            let merged = thenOut.union(elseOut)
            return merged.isEmpty ? inputKinds : merged
        case .splitTee(let primarySteps, let secondarySteps):
            let pEnabled = primarySteps.filter(\.isEnabled)
            let sEnabled = secondarySteps.filter(\.isEnabled)
            let pOut = pEnabled.isEmpty ? [] : Self.outputKinds(for: pEnabled, given: inputKinds, pluginSteps: pluginSteps)
            let sOut = sEnabled.isEmpty ? [] : Self.outputKinds(for: sEnabled, given: inputKinds, pluginSteps: pluginSteps)
            let merged = pOut.union(sOut)
            return merged.isEmpty ? inputKinds : merged
        case .ocrExtract, .cleanText, .translateText, .onDeviceAI, .externalTool:
            return [.text]
        case .convertImage, .captureSmartRedact, .captureGalleryFrame, .captureStitchImages:
            return [.image]
        case .bundleZip, .captureExportPDF:
            return [.file]
        case .renamePattern, .deliverOutput:
            return inputKinds
        case .pluginStep(let pluginID, let stepID, _, _):
            if let desc = pluginSteps.first(where: { $0.pluginID == pluginID && $0.descriptor.id == stepID })?.descriptor {
                return desc.resolvedOutputKinds(given: inputKinds)
            }
            return Set(AssetKind.allCases)
        }
    }

    public static func outputKinds(
        for steps: [WorkflowStep],
        given inputKinds: Set<AssetKind>,
        pluginSteps: [RegisteredPluginFlowStep] = []
    ) -> Set<AssetKind> {
        var kinds = inputKinds
        for step in steps where step.isEnabled {
            kinds = step.kind.outputKinds(given: kinds, pluginSteps: pluginSteps)
        }
        return kinds
    }

    public var isDeliveryStep: Bool {
        if case .deliverOutput = self { return true }
        return false
    }

    public var containsDeliveryStepRecursively: Bool {
        switch self {
        case .deliverOutput:
            return true
        case .conditionalBranch(_, let thenSteps, let elseSteps, _):
            return thenSteps.contains { $0.isEnabled && $0.kind.containsDeliveryStepRecursively }
                || elseSteps.contains { $0.isEnabled && $0.kind.containsDeliveryStepRecursively }
        case .splitTee(let primarySteps, let secondarySteps):
            return primarySteps.contains { $0.isEnabled && $0.kind.containsDeliveryStepRecursively }
                || secondarySteps.contains { $0.isEnabled && $0.kind.containsDeliveryStepRecursively }
        default:
            return false
        }
    }

    public var containsZipStepRecursively: Bool {
        switch self {
        case .bundleZip:
            return true
        case .conditionalBranch(_, let thenSteps, let elseSteps, _):
            return thenSteps.contains { $0.isEnabled && $0.kind.containsZipStepRecursively }
                || elseSteps.contains { $0.isEnabled && $0.kind.containsZipStepRecursively }
        case .splitTee(let primarySteps, let secondarySteps):
            return primarySteps.contains { $0.isEnabled && $0.kind.containsZipStepRecursively }
                || secondarySteps.contains { $0.isEnabled && $0.kind.containsZipStepRecursively }
        default:
            return false
        }
    }

    public var referencesClipboardExpression: Bool {
        switch self {
        case .filterItems(_, _, _, let nameContains):
            return WorkflowExpressionEvaluator.referencesClipboard(in: nameContains)
        case .onDeviceAI(_, let instruction, _):
            return WorkflowExpressionEvaluator.referencesClipboard(in: instruction)
        case .renamePattern(let template):
            return WorkflowExpressionEvaluator.referencesClipboard(in: template)
        case .bundleZip(let baseName):
            return WorkflowExpressionEvaluator.referencesClipboard(in: baseName)
        case .captureExportPDF(let baseName):
            return WorkflowExpressionEvaluator.referencesClipboard(in: baseName)
        case .externalTool(_, let toolName, let arguments):
            return WorkflowExpressionEvaluator.referencesClipboard(in: toolName)
                || arguments.contains { WorkflowExpressionEvaluator.referencesClipboard(in: $0) }
        case .pluginStep(_, _, _, let params):
            return params.values.contains { value in
                if case .string(let str) = value {
                    return WorkflowExpressionEvaluator.referencesClipboard(in: str)
                }
                return false
            }
        case .conditionalBranch(let condition, let thenSteps, let elseSteps, _):
            return condition.referencesClipboardExpression
                || thenSteps.contains { $0.isEnabled && $0.kind.referencesClipboardExpression }
                || elseSteps.contains { $0.isEnabled && $0.kind.referencesClipboardExpression }
        case .splitTee(let primarySteps, let secondarySteps):
            return primarySteps.contains { $0.isEnabled && $0.kind.referencesClipboardExpression }
                || secondarySteps.contains { $0.isEnabled && $0.kind.referencesClipboardExpression }
        default:
            return false
        }
    }

    public var isExternalToolStep: Bool {
        if case .externalTool = self { return true }
        return false
    }

    public func sanitizingExternalCommandBindings(clearedCount: inout Int) -> WorkflowStepKind {
        guard case .externalTool(let commandID, let toolName, let arguments) = self else {
            return self
        }
        if commandID != nil {
            clearedCount += 1
        }
        return .externalTool(commandID: nil, toolName: toolName, arguments: arguments)
    }

    public var childSteps: [WorkflowStep] {
        switch self {
        case .conditionalBranch(_, let thenSteps, let elseSteps, _):
            return thenSteps + elseSteps
        case .splitTee(let primarySteps, let secondarySteps):
            return primarySteps + secondarySteps
        default:
            return []
        }
    }
}

public struct WorkflowStep: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public var isEnabled: Bool
    public var timeoutSeconds: Double
    public var kind: WorkflowStepKind

    public init(
        id: UUID = UUID(),
        isEnabled: Bool = true,
        timeoutSeconds: Double = 30.0,
        kind: WorkflowStepKind
    ) {
        self.id = id
        self.isEnabled = isEnabled
        self.timeoutSeconds = timeoutSeconds
        self.kind = kind
    }
}

public struct SerialWorkflowDefinition: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public var name: String
    public var steps: [WorkflowStep]
    public var failurePolicy: WorkflowFailurePolicy
    public var updatedAt: Date
    public var isPinned: Bool
    public var isPinnedToIslandDrop: Bool
    public var iconName: String
    public var inputSourceMode: WorkflowInputSourceMode
    public var itemErrorPolicy: WorkflowItemErrorPolicy
    public var recipeID: String?
    /// Workspace Profile IDs (`WorkspaceProfile.rawValue` or `CustomWorkspaceProfile.id.uuidString`) this workflow links to (`FLOW-P2-05`).
    public var workspaceProfileIDs: Set<String>

    public init(
        id: UUID = UUID(),
        name: String,
        steps: [WorkflowStep],
        failurePolicy: WorkflowFailurePolicy = .stopAndKeepCompleted,
        updatedAt: Date = Date(),
        isPinned: Bool = false,
        isPinnedToIslandDrop: Bool = false,
        iconName: String = "flow",
        inputSourceMode: WorkflowInputSourceMode = .explicitOrSelected,
        itemErrorPolicy: WorkflowItemErrorPolicy = .stopWorkflow,
        recipeID: String? = nil,
        workspaceProfileIDs: Set<String> = []
    ) {
        self.id = id
        self.name = name
        self.steps = steps
        self.failurePolicy = failurePolicy
        self.updatedAt = updatedAt
        self.isPinned = isPinned
        self.isPinnedToIslandDrop = isPinnedToIslandDrop
        self.iconName = iconName
        self.inputSourceMode = inputSourceMode
        self.itemErrorPolicy = itemErrorPolicy
        self.recipeID = recipeID
        self.workspaceProfileIDs = workspaceProfileIDs
    }

    enum CodingKeys: String, CodingKey {
        case id, name, steps, failurePolicy, updatedAt
        case isPinned, isPinnedToIslandDrop, iconName, inputSourceMode, itemErrorPolicy, recipeID
        case workspaceProfileIDs
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decode(UUID.self, forKey: .id)
        self.name = try c.decode(String.self, forKey: .name)
        self.steps = try c.decode([WorkflowStep].self, forKey: .steps)
        self.failurePolicy = try c.decodeIfPresent(WorkflowFailurePolicy.self, forKey: .failurePolicy) ?? .stopAndKeepCompleted
        self.updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? Date()
        self.isPinned = try c.decodeIfPresent(Bool.self, forKey: .isPinned) ?? false
        self.isPinnedToIslandDrop = try c.decodeIfPresent(Bool.self, forKey: .isPinnedToIslandDrop) ?? false
        self.iconName = try c.decodeIfPresent(String.self, forKey: .iconName) ?? "flow"
        self.inputSourceMode = try c.decodeIfPresent(WorkflowInputSourceMode.self, forKey: .inputSourceMode) ?? .explicitOrSelected
        self.itemErrorPolicy = try c.decodeIfPresent(WorkflowItemErrorPolicy.self, forKey: .itemErrorPolicy) ?? .stopWorkflow
        self.recipeID = try c.decodeIfPresent(String.self, forKey: .recipeID)
        self.workspaceProfileIDs = try c.decodeIfPresent(Set<String>.self, forKey: .workspaceProfileIDs) ?? []
    }

    public mutating func appendStep(_ step: WorkflowStep) {
        steps.append(step)
        updatedAt = Date()
    }

    /// Inserts a processing step before any trailing `.deliverOutput` anchor, or at a specific index.
    public mutating func insertStep(_ step: WorkflowStep, at index: Int? = nil) {
        if let index {
            let clamped = max(0, min(steps.count, index))
            steps.insert(step, at: clamped)
        } else if !step.kind.isDeliveryStep, let lastIdx = steps.indices.last, steps[lastIdx].kind.isDeliveryStep {
            steps.insert(step, at: lastIdx)
        } else {
            steps.append(step)
        }
        updatedAt = Date()
    }

    @discardableResult
    public mutating func duplicateStep(id: UUID) -> WorkflowStep? {
        guard let idx = steps.firstIndex(where: { $0.id == id }) else { return nil }
        let original = steps[idx]
        let copy = WorkflowStep(
            id: UUID(),
            isEnabled: original.isEnabled,
            timeoutSeconds: original.timeoutSeconds,
            kind: original.kind
        )
        steps.insert(copy, at: idx + 1)
        updatedAt = Date()
        return copy
    }

    @discardableResult
    public mutating func removeStep(id: UUID) -> Bool {
        guard let idx = steps.firstIndex(where: { $0.id == id }) else { return false }
        steps.remove(at: idx)
        updatedAt = Date()
        return true
    }

    @discardableResult
    public mutating func moveStepUp(id: UUID) -> Bool {
        guard let idx = steps.firstIndex(where: { $0.id == id }), idx > 0 else { return false }
        steps.swapAt(idx, idx - 1)
        updatedAt = Date()
        return true
    }

    @discardableResult
    public mutating func moveStepDown(id: UUID) -> Bool {
        guard let idx = steps.firstIndex(where: { $0.id == id }), idx + 1 < steps.count else { return false }
        steps.swapAt(idx, idx + 1)
        updatedAt = Date()
        return true
    }

    @discardableResult
    public mutating func moveStep(id: UUID, toIndex targetIndex: Int) -> Bool {
        guard let fromIndex = steps.firstIndex(where: { $0.id == id }) else { return false }
        let clamped = max(0, min(steps.count - 1, targetIndex))
        guard fromIndex != clamped else { return false }
        let element = steps.remove(at: fromIndex)
        steps.insert(element, at: clamped)
        updatedAt = Date()
        return true
    }

    public func findStep(id: UUID) -> WorkflowStep? {
        for step in steps {
            if step.id == id { return step }
            if let nested = step.kind.childSteps.first(where: { $0.id == id }) {
                return nested
            }
        }
        return nil
    }

    public func allStepsFlattened() -> [WorkflowStep] {
        var result: [WorkflowStep] = []
        for step in steps {
            result.append(step)
            result.append(contentsOf: step.kind.childSteps)
        }
        return result
    }

    public mutating func updateStep(_ updated: WorkflowStep) {
        if let idx = steps.firstIndex(where: { $0.id == updated.id }) {
            steps[idx] = updated
            updatedAt = Date()
            return
        }
        for idx in steps.indices {
            switch steps[idx].kind {
            case .conditionalBranch(let condition, var thenSteps, var elseSteps, let elsePassthrough):
                if let tIdx = thenSteps.firstIndex(where: { $0.id == updated.id }) {
                    thenSteps[tIdx] = updated
                    steps[idx].kind = .conditionalBranch(condition: condition, thenSteps: thenSteps, elseSteps: elseSteps, elsePassthrough: elsePassthrough)
                    updatedAt = Date()
                    return
                }
                if let eIdx = elseSteps.firstIndex(where: { $0.id == updated.id }) {
                    elseSteps[eIdx] = updated
                    steps[idx].kind = .conditionalBranch(condition: condition, thenSteps: thenSteps, elseSteps: elseSteps, elsePassthrough: elsePassthrough)
                    updatedAt = Date()
                    return
                }
            case .splitTee(var primarySteps, var secondarySteps):
                if let pIdx = primarySteps.firstIndex(where: { $0.id == updated.id }) {
                    primarySteps[pIdx] = updated
                    steps[idx].kind = .splitTee(primarySteps: primarySteps, secondarySteps: secondarySteps)
                    updatedAt = Date()
                    return
                }
                if let sIdx = secondarySteps.firstIndex(where: { $0.id == updated.id }) {
                    secondarySteps[sIdx] = updated
                    steps[idx].kind = .splitTee(primarySteps: primarySteps, secondarySteps: secondarySteps)
                    updatedAt = Date()
                    return
                }
            default:
                break
            }
        }
    }

    public mutating func insertSubStep(
        _ step: WorkflowStep,
        intoParentID parentID: UUID,
        lane: WorkflowBranchLane,
        at index: Int? = nil
    ) {
        guard !step.kind.isControlFlow,
              let idx = steps.firstIndex(where: { $0.id == parentID }) else { return }

        func insert(into list: inout [WorkflowStep]) {
            if let index {
                let clamped = max(0, min(list.count, index))
                list.insert(step, at: clamped)
            } else if !step.kind.isDeliveryStep, let lastIdx = list.indices.last, list[lastIdx].kind.isDeliveryStep {
                list.insert(step, at: lastIdx)
            } else {
                list.append(step)
            }
        }

        switch (steps[idx].kind, lane) {
        case (.conditionalBranch(let condition, var thenSteps, let elseSteps, let elsePassthrough), .thenBranch):
            insert(into: &thenSteps)
            steps[idx].kind = .conditionalBranch(condition: condition, thenSteps: thenSteps, elseSteps: elseSteps, elsePassthrough: elsePassthrough)
            updatedAt = Date()
        case (.conditionalBranch(let condition, let thenSteps, var elseSteps, let elsePassthrough), .elseBranch):
            insert(into: &elseSteps)
            steps[idx].kind = .conditionalBranch(condition: condition, thenSteps: thenSteps, elseSteps: elseSteps, elsePassthrough: elsePassthrough)
            updatedAt = Date()
        case (.splitTee(var primarySteps, let secondarySteps), .splitPrimary):
            insert(into: &primarySteps)
            steps[idx].kind = .splitTee(primarySteps: primarySteps, secondarySteps: secondarySteps)
            updatedAt = Date()
        case (.splitTee(let primarySteps, var secondarySteps), .splitSecondary):
            insert(into: &secondarySteps)
            steps[idx].kind = .splitTee(primarySteps: primarySteps, secondarySteps: secondarySteps)
            updatedAt = Date()
        default:
            break
        }
    }

    @discardableResult
    public mutating func removeSubStep(id: UUID, fromParentID parentID: UUID, lane: WorkflowBranchLane) -> Bool {
        guard let idx = steps.firstIndex(where: { $0.id == parentID }) else { return false }
        switch (steps[idx].kind, lane) {
        case (.conditionalBranch(let condition, var thenSteps, let elseSteps, let elsePassthrough), .thenBranch):
            guard let removeIdx = thenSteps.firstIndex(where: { $0.id == id }) else { return false }
            thenSteps.remove(at: removeIdx)
            steps[idx].kind = .conditionalBranch(condition: condition, thenSteps: thenSteps, elseSteps: elseSteps, elsePassthrough: elsePassthrough)
            updatedAt = Date()
            return true
        case (.conditionalBranch(let condition, let thenSteps, var elseSteps, let elsePassthrough), .elseBranch):
            guard let removeIdx = elseSteps.firstIndex(where: { $0.id == id }) else { return false }
            elseSteps.remove(at: removeIdx)
            steps[idx].kind = .conditionalBranch(condition: condition, thenSteps: thenSteps, elseSteps: elseSteps, elsePassthrough: elsePassthrough)
            updatedAt = Date()
            return true
        case (.splitTee(var primarySteps, let secondarySteps), .splitPrimary):
            guard let removeIdx = primarySteps.firstIndex(where: { $0.id == id }) else { return false }
            primarySteps.remove(at: removeIdx)
            steps[idx].kind = .splitTee(primarySteps: primarySteps, secondarySteps: secondarySteps)
            updatedAt = Date()
            return true
        case (.splitTee(let primarySteps, var secondarySteps), .splitSecondary):
            guard let removeIdx = secondarySteps.firstIndex(where: { $0.id == id }) else { return false }
            secondarySteps.remove(at: removeIdx)
            steps[idx].kind = .splitTee(primarySteps: primarySteps, secondarySteps: secondarySteps)
            updatedAt = Date()
            return true
        default:
            return false
        }
    }

    @discardableResult
    public mutating func moveSubStep(id: UUID, inParentID parentID: UUID, lane: WorkflowBranchLane, offset: Int) -> Bool {
        guard let idx = steps.firstIndex(where: { $0.id == parentID }) else { return false }
        func move(in list: inout [WorkflowStep]) -> Bool {
            guard let from = list.firstIndex(where: { $0.id == id }) else { return false }
            let target = from + offset
            guard list.indices.contains(target), target != from else { return false }
            list.swapAt(from, target)
            return true
        }
        switch (steps[idx].kind, lane) {
        case (.conditionalBranch(let condition, var thenSteps, let elseSteps, let elsePassthrough), .thenBranch):
            guard move(in: &thenSteps) else { return false }
            steps[idx].kind = .conditionalBranch(condition: condition, thenSteps: thenSteps, elseSteps: elseSteps, elsePassthrough: elsePassthrough)
            updatedAt = Date()
            return true
        case (.conditionalBranch(let condition, let thenSteps, var elseSteps, let elsePassthrough), .elseBranch):
            guard move(in: &elseSteps) else { return false }
            steps[idx].kind = .conditionalBranch(condition: condition, thenSteps: thenSteps, elseSteps: elseSteps, elsePassthrough: elsePassthrough)
            updatedAt = Date()
            return true
        case (.splitTee(var primarySteps, let secondarySteps), .splitPrimary):
            guard move(in: &primarySteps) else { return false }
            steps[idx].kind = .splitTee(primarySteps: primarySteps, secondarySteps: secondarySteps)
            updatedAt = Date()
            return true
        case (.splitTee(let primarySteps, var secondarySteps), .splitSecondary):
            guard move(in: &secondarySteps) else { return false }
            steps[idx].kind = .splitTee(primarySteps: primarySteps, secondarySteps: secondarySteps)
            updatedAt = Date()
            return true
        default:
            return false
        }
    }

    /// Computes input asset kinds accepted by the workflow's first enabled step (`FLOW-P1-07`).
    public func acceptedInputKinds(pluginSteps: [RegisteredPluginFlowStep] = []) -> Set<AssetKind> {
        guard let firstEnabled = steps.first(where: \.isEnabled) else {
            return Set(AssetKind.allCases)
        }
        return firstEnabled.kind.acceptedInputKinds(pluginSteps: pluginSteps)
    }

    /// Computes output kinds produced by the last enabled step up to `stepIndex` (or end of chain).
    public func outputKinds(
        upToStepIndex limit: Int? = nil,
        pluginSteps: [RegisteredPluginFlowStep] = []
    ) -> Set<AssetKind> {
        let enabled = steps.filter(\.isEnabled)
        var kinds = Set(AssetKind.allCases)
        let upper = limit.map { min($0, enabled.count) } ?? enabled.count
        for idx in 0..<max(0, upper) {
            kinds = enabled[idx].kind.outputKinds(given: kinds, pluginSteps: pluginSteps)
        }
        return kinds
    }

    /// Namespaced shortcut ID registered by `FlowPlugin` for per-workflow global hotkeys (`ADR-022`, `ADR-023`).
    public var shortcutActionID: String {
        "builtin.flow.run.\(id.uuidString)"
    }

    /// Three editable starter serial workflows (`FLOW-02`, `FLOW-P1-02`).
    public static func defaultStarterWorkflows() -> [SerialWorkflowDefinition] {
        [
            SerialWorkflowDefinition(
                id: UUID(uuidString: "A1000000-0000-4000-8000-000000000001")!,
                name: "OCR Clean & Copy",
                steps: [
                    WorkflowStep(
                        id: UUID(uuidString: "B1000000-0000-4000-8000-000000000001")!,
                        timeoutSeconds: 30,
                        kind: .ocrExtract(languages: [.zhHans, .zhHant, .enUS], cleanLineWraps: true)
                    ),
                    WorkflowStep(
                        id: UUID(uuidString: "B1000000-0000-4000-8000-000000000002")!,
                        timeoutSeconds: 15,
                        kind: .cleanText(mergeLineWraps: true, trimWhitespace: true, collapseBlankLines: true)
                    ),
                    WorkflowStep(
                        id: UUID(uuidString: "B1000000-0000-4000-8000-000000000003")!,
                        timeoutSeconds: 15,
                        kind: .deliverOutput(copyTextToPasteboard: true, saveToDesk: true, exportDirectoryPath: nil)
                    )
                ],
                failurePolicy: .stopAndKeepCompleted,
                isPinned: true,
                iconName: "ocr",
                recipeID: FlowRecipeID.ocrCleanCopy.rawValue
            ),
            SerialWorkflowDefinition(
                id: UUID(uuidString: "A1000000-0000-4000-8000-000000000002")!,
                name: "Image Resize & HEIC Export",
                steps: [
                    WorkflowStep(
                        id: UUID(uuidString: "B2000000-0000-4000-8000-000000000001")!,
                        timeoutSeconds: 45,
                        kind: .convertImage(format: .heic, compressionQuality: 0.85, maxPixelDimension: 1920, stripMetadata: false)
                    ),
                    WorkflowStep(
                        id: UUID(uuidString: "B2000000-0000-4000-8000-000000000002")!,
                        timeoutSeconds: 15,
                        kind: .renamePattern(template: "weave_{date}_{index}")
                    ),
                    WorkflowStep(
                        id: UUID(uuidString: "B2000000-0000-4000-8000-000000000003")!,
                        timeoutSeconds: 15,
                        kind: .deliverOutput(copyTextToPasteboard: false, saveToDesk: true, exportDirectoryPath: nil)
                    )
                ],
                failurePolicy: .stopAndKeepCompleted,
                iconName: "convert",
                recipeID: FlowRecipeID.imageResizeHEIC.rawValue
            ),
            SerialWorkflowDefinition(
                id: UUID(uuidString: "A1000000-0000-4000-8000-000000000003")!,
                name: "Rename & Safe ZIP Bundle",
                steps: [
                    WorkflowStep(
                        id: UUID(uuidString: "B3000000-0000-4000-8000-000000000001")!,
                        timeoutSeconds: 15,
                        kind: .renamePattern(template: "weave_{date}_{index}")
                    ),
                    WorkflowStep(
                        id: UUID(uuidString: "B3000000-0000-4000-8000-000000000002")!,
                        timeoutSeconds: 45,
                        kind: .bundleZip(archiveBaseName: "WeavePivot-Archive")
                    ),
                    WorkflowStep(
                        id: UUID(uuidString: "B3000000-0000-4000-8000-000000000003")!,
                        timeoutSeconds: 15,
                        kind: .deliverOutput(copyTextToPasteboard: false, saveToDesk: true, exportDirectoryPath: nil)
                    )
                ],
                failurePolicy: .stopAndKeepCompleted,
                iconName: "archive",
                recipeID: FlowRecipeID.renameSafeZip.rawValue
            )
        ]
    }
}

// MARK: - Curated Built-in Flow Recipes (`ADR-023`, `FLOW-P1-02`)

public enum FlowRecipeID: String, CaseIterable, Codable, Sendable, Identifiable {
    case ocrCleanCopy = "recipe.ocrCleanCopy"
    case ocrTranslateCopy = "recipe.ocrTranslateCopy"
    case ocrExtractStructuredJSON = "recipe.ocrExtractStructuredJSON"
    case captureRedactFrame = "recipe.captureRedactFrame"
    case screenshotSplitOCRAndFrame = "recipe.screenshotSplitOCRAndFrame"
    case smartImageSizeRoute = "recipe.smartImageSizeRoute"
    case exifScrubCompressZip = "recipe.exifScrubCompressZip"
    case imageResizeHEIC = "recipe.imageResizeHEIC"
    case logRedactCopy = "recipe.logRedactCopy"
    case renameSafeZip = "recipe.renameSafeZip"

    public var id: String { rawValue }

    public var titleKey: String {
        switch self {
        case .ocrCleanCopy: "flow.recipe.ocrCleanCopy.title"
        case .ocrTranslateCopy: "flow.recipe.ocrTranslateCopy.title"
        case .ocrExtractStructuredJSON: "flow.recipe.ocrExtractJSON.title"
        case .captureRedactFrame: "flow.recipe.captureRedactFrame.title"
        case .screenshotSplitOCRAndFrame: "flow.recipe.screenshotSplitOCRAndFrame.title"
        case .smartImageSizeRoute: "flow.recipe.smartImageSizeRoute.title"
        case .exifScrubCompressZip: "flow.recipe.exifScrubCompressZip.title"
        case .imageResizeHEIC: "flow.recipe.imageResizeHEIC.title"
        case .logRedactCopy: "flow.recipe.logRedactCopy.title"
        case .renameSafeZip: "flow.recipe.renameSafeZip.title"
        }
    }

    public var iconName: String {
        switch self {
        case .ocrCleanCopy: "ocr"
        case .ocrTranslateCopy: "translateText"
        case .ocrExtractStructuredJSON: "aiSpark"
        case .captureRedactFrame: "galleryFrame"
        case .screenshotSplitOCRAndFrame: "flowFork"
        case .smartImageSizeRoute: "flowBranch"
        case .exifScrubCompressZip: "exifScrub"
        case .imageResizeHEIC: "convert"
        case .logRedactCopy: "textRedact"
        case .renameSafeZip: "archive"
        }
    }

    public var acceptedKinds: Set<AssetKind> {
        switch self {
        case .ocrCleanCopy, .ocrTranslateCopy, .ocrExtractStructuredJSON, .captureRedactFrame, .screenshotSplitOCRAndFrame, .smartImageSizeRoute, .exifScrubCompressZip, .imageResizeHEIC: [.image]
        case .logRedactCopy: [.text]
        case .renameSafeZip: Set(AssetKind.allCases)
        }
    }

    public func instantiateWorkflow(name: String, defaultTimeout: Double = 30.0) -> SerialWorkflowDefinition {
        let t = max(5.0, min(300.0, defaultTimeout))
        switch self {
        case .ocrCleanCopy:
            return SerialWorkflowDefinition(
                name: name,
                steps: [
                    WorkflowStep(timeoutSeconds: t, kind: .ocrExtract(languages: [.zhHans, .zhHant, .enUS], cleanLineWraps: true)),
                    WorkflowStep(timeoutSeconds: min(t, 15), kind: .cleanText(mergeLineWraps: true, trimWhitespace: true, collapseBlankLines: true)),
                    WorkflowStep(timeoutSeconds: min(t, 15), kind: .deliverOutput(copyTextToPasteboard: true, saveToDesk: true, exportDirectoryPath: nil))
                ],
                iconName: iconName,
                recipeID: rawValue
            )
        case .ocrTranslateCopy:
            return SerialWorkflowDefinition(
                name: name,
                steps: [
                    WorkflowStep(timeoutSeconds: t, kind: .ocrExtract(languages: [.zhHans, .zhHant, .enUS, .jaJP], cleanLineWraps: true)),
                    WorkflowStep(timeoutSeconds: min(t, 15), kind: .cleanText(mergeLineWraps: true, trimWhitespace: true, collapseBlankLines: true)),
                    WorkflowStep(timeoutSeconds: max(t, 30), kind: .translateText(sourceLanguage: "auto", targetLanguage: "auto", outputMode: .translatedOnly)),
                    WorkflowStep(timeoutSeconds: min(t, 15), kind: .deliverOutput(copyTextToPasteboard: true, saveToDesk: true, exportDirectoryPath: nil))
                ],
                iconName: iconName,
                recipeID: rawValue
            )
        case .ocrExtractStructuredJSON:
            return SerialWorkflowDefinition(
                name: name,
                steps: [
                    WorkflowStep(timeoutSeconds: t, kind: .ocrExtract(languages: [.zhHans, .zhHant, .enUS], cleanLineWraps: true)),
                    WorkflowStep(timeoutSeconds: max(t, 45), kind: .onDeviceAI(task: .extractStructured, instruction: "", outputFormat: .json)),
                    WorkflowStep(timeoutSeconds: min(t, 15), kind: .deliverOutput(copyTextToPasteboard: true, saveToDesk: true, exportDirectoryPath: nil))
                ],
                iconName: iconName,
                recipeID: rawValue
            )
        case .captureRedactFrame:
            return SerialWorkflowDefinition(
                name: name,
                steps: [
                    WorkflowStep(timeoutSeconds: t, kind: .captureSmartRedact(styleRaw: "secureMosaic", includeFaces: true)),
                    WorkflowStep(timeoutSeconds: t, kind: .captureGalleryFrame(backdropRaw: "songCeladon", aspectRaw: "auto", chromeRaw: "minimalMacOS", autoBalance: true, sealEnabled: true)),
                    WorkflowStep(timeoutSeconds: t, kind: .convertImage(format: .png, compressionQuality: 0.9, maxPixelDimension: 2560, stripMetadata: true)),
                    WorkflowStep(timeoutSeconds: min(t, 15), kind: .deliverOutput(copyTextToPasteboard: false, saveToDesk: true, exportDirectoryPath: nil))
                ],
                iconName: iconName,
                recipeID: rawValue
            )
        case .screenshotSplitOCRAndFrame:
            return SerialWorkflowDefinition(
                name: name,
                steps: [
                    WorkflowStep(
                        timeoutSeconds: max(t, 45),
                        kind: .splitTee(
                            primarySteps: [
                                WorkflowStep(timeoutSeconds: t, kind: .ocrExtract(languages: [.zhHans, .enUS], cleanLineWraps: true)),
                                WorkflowStep(timeoutSeconds: min(t, 15), kind: .cleanText(mergeLineWraps: true, trimWhitespace: true, collapseBlankLines: true)),
                                WorkflowStep(timeoutSeconds: min(t, 15), kind: .deliverOutput(copyTextToPasteboard: true, saveToDesk: false, exportDirectoryPath: nil))
                            ],
                            secondarySteps: [
                                WorkflowStep(timeoutSeconds: t, kind: .captureSmartRedact(styleRaw: "secureMosaic", includeFaces: true)),
                                WorkflowStep(timeoutSeconds: t, kind: .captureGalleryFrame(backdropRaw: "songCeladon", aspectRaw: "auto", chromeRaw: "minimalMacOS", autoBalance: true, sealEnabled: true)),
                                WorkflowStep(timeoutSeconds: min(t, 15), kind: .deliverOutput(copyTextToPasteboard: false, saveToDesk: true, exportDirectoryPath: nil))
                            ]
                        )
                    )
                ],
                iconName: iconName,
                recipeID: rawValue
            )
        case .smartImageSizeRoute:
            return SerialWorkflowDefinition(
                name: name,
                steps: [
                    WorkflowStep(
                        timeoutSeconds: max(t, 45),
                        kind: .conditionalBranch(
                            condition: .byteSizeAtLeastKB(500),
                            thenSteps: [
                                WorkflowStep(timeoutSeconds: t, kind: .convertImage(format: .heic, compressionQuality: 0.82, maxPixelDimension: 1920, stripMetadata: true))
                            ],
                            elseSteps: [],
                            elsePassthrough: true
                        )
                    ),
                    WorkflowStep(timeoutSeconds: min(t, 15), kind: .renamePattern(template: "weave_{date:yyyy-MM}_{index}")),
                    WorkflowStep(timeoutSeconds: min(t, 15), kind: .deliverOutput(copyTextToPasteboard: false, saveToDesk: true, exportDirectoryPath: nil))
                ],
                iconName: iconName,
                itemErrorPolicy: .skipFailedItems,
                recipeID: rawValue
            )
        case .exifScrubCompressZip:
            return SerialWorkflowDefinition(
                name: name,
                steps: [
                    WorkflowStep(timeoutSeconds: t, kind: .pluginStep(pluginID: "builtin.archiveConvert", stepID: "toolbox.exifScrub", title: "EXIF", parameters: [:])),
                    WorkflowStep(timeoutSeconds: t, kind: .convertImage(format: .jpeg, compressionQuality: 0.82, maxPixelDimension: 1920, stripMetadata: true)),
                    WorkflowStep(timeoutSeconds: min(t, 15), kind: .renamePattern(template: "clean_{date}_{index}")),
                    WorkflowStep(timeoutSeconds: max(t, 45), kind: .bundleZip(archiveBaseName: "WeavePivot-Photos")),
                    WorkflowStep(timeoutSeconds: min(t, 15), kind: .deliverOutput(copyTextToPasteboard: false, saveToDesk: true, exportDirectoryPath: nil))
                ],
                iconName: iconName,
                itemErrorPolicy: .skipFailedItems,
                recipeID: rawValue
            )
        case .imageResizeHEIC:
            return SerialWorkflowDefinition(
                name: name,
                steps: [
                    WorkflowStep(timeoutSeconds: max(t, 45), kind: .convertImage(format: .heic, compressionQuality: 0.85, maxPixelDimension: 1920, stripMetadata: true)),
                    WorkflowStep(timeoutSeconds: min(t, 15), kind: .renamePattern(template: "weave_{date}_{index}")),
                    WorkflowStep(timeoutSeconds: min(t, 15), kind: .deliverOutput(copyTextToPasteboard: false, saveToDesk: true, exportDirectoryPath: nil))
                ],
                iconName: iconName,
                itemErrorPolicy: .skipFailedItems,
                recipeID: rawValue
            )
        case .logRedactCopy:
            return SerialWorkflowDefinition(
                name: name,
                steps: [
                    WorkflowStep(timeoutSeconds: min(t, 20), kind: .pluginStep(pluginID: "builtin.archiveConvert", stepID: "toolbox.textRedact", title: "Redact", parameters: ["style": .string("taggedPlaceholder")])),
                    WorkflowStep(timeoutSeconds: min(t, 15), kind: .cleanText(mergeLineWraps: false, trimWhitespace: true, collapseBlankLines: true)),
                    WorkflowStep(timeoutSeconds: min(t, 15), kind: .deliverOutput(copyTextToPasteboard: true, saveToDesk: true, exportDirectoryPath: nil))
                ],
                iconName: iconName,
                inputSourceMode: .latestClipboard,
                recipeID: rawValue
            )
        case .renameSafeZip:
            return SerialWorkflowDefinition(
                name: name,
                steps: [
                    WorkflowStep(timeoutSeconds: min(t, 15), kind: .renamePattern(template: "weave_{date}_{index}")),
                    WorkflowStep(timeoutSeconds: max(t, 45), kind: .bundleZip(archiveBaseName: "WeavePivot-Archive")),
                    WorkflowStep(timeoutSeconds: min(t, 15), kind: .deliverOutput(copyTextToPasteboard: false, saveToDesk: true, exportDirectoryPath: nil))
                ],
                iconName: iconName,
                recipeID: rawValue
            )
        }
    }
}
