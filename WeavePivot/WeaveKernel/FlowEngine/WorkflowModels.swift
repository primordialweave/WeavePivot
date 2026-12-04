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
    case ocrExtract
    case cleanText
    case convertImage
    case captureSmartRedact
    case captureGalleryFrame
    case captureStitchImages
    case captureExportPDF
    case renamePattern
    case bundleZip
    case deliverOutput
    case pluginStep

    public var id: String { rawValue }

    /// Templates shown in the built-in operator catalog (plugin steps are merged dynamically).
    public static var builtInTemplates: [WorkflowStepTemplate] {
        allCases.filter { $0 != .pluginStep }
    }

    public var localizationKey: String {
        switch self {
        case .filterItems: "flow.step.kind.filterItems"
        case .ocrExtract: "flow.step.kind.ocrExtract"
        case .cleanText: "flow.step.kind.cleanText"
        case .convertImage: "flow.step.kind.convertImage"
        case .captureSmartRedact: "flow.step.kind.captureSmartRedact"
        case .captureGalleryFrame: "flow.step.kind.captureGalleryFrame"
        case .captureStitchImages: "flow.step.kind.captureStitchImages"
        case .captureExportPDF: "flow.step.kind.captureExportPDF"
        case .renamePattern: "flow.step.kind.renamePattern"
        case .bundleZip: "flow.step.kind.bundleZip"
        case .deliverOutput: "flow.step.kind.deliverOutput"
        case .pluginStep: "flow.step.kind.pluginStep"
        }
    }

    public var category: FlowOperatorCategory {
        switch self {
        case .filterItems, .renamePattern, .deliverOutput: .automation
        case .ocrExtract, .cleanText: .textClean
        case .convertImage, .captureSmartRedact, .captureGalleryFrame, .captureStitchImages: .imageMedia
        case .captureExportPDF, .bundleZip: .document
        case .pluginStep: .plugin
        }
    }

    public var iconName: String {
        switch self {
        case .filterItems: "sortFilter"
        case .ocrExtract: "ocr"
        case .cleanText: "textClean"
        case .convertImage: "convert"
        case .captureSmartRedact: "mosaic"
        case .captureGalleryFrame: "galleryFrame"
        case .captureStitchImages: "imageStitch"
        case .captureExportPDF: "filePDF"
        case .renamePattern: "batchRename"
        case .bundleZip: "archive"
        case .deliverOutput: "export"
        case .pluginStep: "plugins"
        }
    }

    public var keywords: String {
        switch self {
        case .filterItems: "filter screen kind size shaixuan guolv 筛选 过滤"
        case .ocrExtract: "ocr vision text recognize shizi 识字 提取文字"
        case .cleanText: "clean text line wrap trim qingxi wenben 清洗 换行"
        case .convertImage: "convert image png jpeg heic resize zhuanhuan tupian 图片转换 压缩"
        case .captureSmartRedact: "redact mosaic privacy mask tuomin damai 脱敏 打码 马赛克"
        case .captureGalleryFrame: "frame song celadon backdrop zhuangbiao 宋瓷 装裱 画框"
        case .captureStitchImages: "stitch combine long image pinjie changtu 拼接 长图"
        case .captureExportPDF: "pdf export multi page daochu 导出PDF"
        case .renamePattern: "rename template filename chongmingming 重命名"
        case .bundleZip: "zip archive bundle compress dabao yasuo 打包 压缩"
        case .deliverOutput: "deliver export save desk pasteboard jiaofu shuchu 交付 导出 复制"
        case .pluginStep: "plugin extension chajian 插件"
        }
    }

    public var acceptedInputKinds: Set<AssetKind> {
        switch self {
        case .ocrExtract, .convertImage, .captureSmartRedact, .captureGalleryFrame, .captureStitchImages, .captureExportPDF:
            [.image]
        case .cleanText:
            [.text]
        case .filterItems, .renamePattern, .bundleZip, .deliverOutput, .pluginStep:
            Set(AssetKind.allCases)
        }
    }

    public func makeDefaultStep(timeoutSeconds: Double = 30.0) -> WorkflowStep {
        let clampedTimeout = max(5.0, min(300.0, timeoutSeconds))
        let kind: WorkflowStepKind = switch self {
        case .filterItems:
            .filterItems(allowedKinds: [.image, .text, .file, .link], minKB: nil, maxKB: nil, nameContains: "")
        case .ocrExtract:
            .ocrExtract(languages: [.zhHans, .enUS], cleanLineWraps: true)
        case .cleanText:
            .cleanText(mergeLineWraps: true, trimWhitespace: true, collapseBlankLines: true)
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
        case .pluginStep:
            .pluginStep(pluginID: "", stepID: "", title: "", parameters: [:])
        }
        return WorkflowStep(isEnabled: true, timeoutSeconds: clampedTimeout, kind: kind)
    }
}

public enum WorkflowStepKind: Codable, Sendable, Equatable {
    case filterItems(allowedKinds: Set<AssetKind>, minKB: Int?, maxKB: Int?, nameContains: String)
    case ocrExtract(languages: [OCRLanguageOption], cleanLineWraps: Bool)
    case cleanText(mergeLineWraps: Bool, trimWhitespace: Bool, collapseBlankLines: Bool)
    case convertImage(format: ImageOutputFormat, compressionQuality: Double, maxPixelDimension: Int?, stripMetadata: Bool)
    case captureSmartRedact(styleRaw: String, includeFaces: Bool)
    case captureGalleryFrame(backdropRaw: String, aspectRaw: String, chromeRaw: String, autoBalance: Bool, sealEnabled: Bool)
    case captureStitchImages(axis: CaptureStitchAxis, spacing: Int)
    case captureExportPDF(documentBaseName: String)
    case renamePattern(template: String)
    case bundleZip(archiveBaseName: String)
    case deliverOutput(copyTextToPasteboard: Bool, saveToDesk: Bool, exportDirectoryPath: String?)
    case pluginStep(pluginID: String, stepID: String, title: String, parameters: [String: PluginSettingValue])

    public var template: WorkflowStepTemplate {
        switch self {
        case .filterItems: .filterItems
        case .ocrExtract: .ocrExtract
        case .cleanText: .cleanText
        case .convertImage: .convertImage
        case .captureSmartRedact: .captureSmartRedact
        case .captureGalleryFrame: .captureGalleryFrame
        case .captureStitchImages: .captureStitchImages
        case .captureExportPDF: .captureExportPDF
        case .renamePattern: .renamePattern
        case .bundleZip: .bundleZip
        case .deliverOutput: .deliverOutput
        case .pluginStep: .pluginStep
        }
    }

    public var requiredInputKind: AssetKind? {
        switch self {
        case .ocrExtract, .convertImage, .captureSmartRedact, .captureGalleryFrame, .captureStitchImages, .captureExportPDF: .image
        case .cleanText: .text
        case .filterItems, .renamePattern, .bundleZip, .deliverOutput, .pluginStep: nil
        }
    }

    public func acceptedInputKinds(pluginSteps: [RegisteredPluginFlowStep] = []) -> Set<AssetKind> {
        switch self {
        case .ocrExtract, .convertImage, .captureSmartRedact, .captureGalleryFrame, .captureStitchImages, .captureExportPDF:
            return [.image]
        case .cleanText:
            return [.text]
        case .filterItems(let allowedKinds, _, _, _):
            return allowedKinds.isEmpty ? Set(AssetKind.allCases) : allowedKinds
        case .renamePattern, .bundleZip, .deliverOutput:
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
        case .ocrExtract, .cleanText:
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

    public var isDeliveryStep: Bool {
        if case .deliverOutput = self { return true }
        return false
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
        recipeID: String? = nil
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
    }

    enum CodingKeys: String, CodingKey {
        case id, name, steps, failurePolicy, updatedAt
        case isPinned, isPinnedToIslandDrop, iconName, inputSourceMode, itemErrorPolicy, recipeID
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

    public mutating func updateStep(_ updated: WorkflowStep) {
        guard let idx = steps.firstIndex(where: { $0.id == updated.id }) else { return }
        steps[idx] = updated
        updatedAt = Date()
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
    case captureRedactFrame = "recipe.captureRedactFrame"
    case exifScrubCompressZip = "recipe.exifScrubCompressZip"
    case imageResizeHEIC = "recipe.imageResizeHEIC"
    case logRedactCopy = "recipe.logRedactCopy"
    case renameSafeZip = "recipe.renameSafeZip"

    public var id: String { rawValue }

    public var titleKey: String {
        switch self {
        case .ocrCleanCopy: "flow.recipe.ocrCleanCopy.title"
        case .captureRedactFrame: "flow.recipe.captureRedactFrame.title"
        case .exifScrubCompressZip: "flow.recipe.exifScrubCompressZip.title"
        case .imageResizeHEIC: "flow.recipe.imageResizeHEIC.title"
        case .logRedactCopy: "flow.recipe.logRedactCopy.title"
        case .renameSafeZip: "flow.recipe.renameSafeZip.title"
        }
    }

    public var iconName: String {
        switch self {
        case .ocrCleanCopy: "ocr"
        case .captureRedactFrame: "galleryFrame"
        case .exifScrubCompressZip: "exifScrub"
        case .imageResizeHEIC: "convert"
        case .logRedactCopy: "textRedact"
        case .renameSafeZip: "archive"
        }
    }

    public var acceptedKinds: Set<AssetKind> {
        switch self {
        case .ocrCleanCopy, .captureRedactFrame, .exifScrubCompressZip, .imageResizeHEIC: [.image]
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

// MARK: - Portable `.weaveflow` Recipe Export / Safe Import (`FLOW-P1-02`)

public struct WeaveFlowExportDocument: Codable, Sendable, Equatable {
    public static let currentSchemaVersion = 2

    public let schemaVersion: Int
    public let exportedAt: Date
    public let workflow: SerialWorkflowDefinition
    public let requiredPluginIDs: [String]

    public init(workflow: SerialWorkflowDefinition, exportedAt: Date = Date()) {
        self.schemaVersion = Self.currentSchemaVersion
        self.exportedAt = exportedAt
        // Never export local filesystem export paths into shareable recipes (privacy & path safety).
        var sanitized = workflow
        sanitized.steps = workflow.steps.map { step in
            var copy = step
            if case .deliverOutput(let copyText, let saveToDesk, _) = step.kind {
                copy.kind = .deliverOutput(copyTextToPasteboard: copyText, saveToDesk: saveToDesk || !copyText, exportDirectoryPath: nil)
            }
            return copy
        }
        self.workflow = sanitized
        var plugins: Set<String> = []
        for step in sanitized.steps {
            if case .pluginStep(let pluginID, _, _, _) = step.kind, !pluginID.isEmpty {
                plugins.insert(pluginID)
            }
        }
        self.requiredPluginIDs = plugins.sorted()
    }

    public func encodedJSON() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }

    /// Decodes a `.weaveflow` payload and strips any untrusted filesystem export paths, assigning fresh IDs.
    public static func decodeSanitized(from data: Data) throws -> (workflow: SerialWorkflowDefinition, requiredPluginIDs: [String]) {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let doc = try decoder.decode(WeaveFlowExportDocument.self, from: data)
        var imported = doc.workflow
        let cleanName = imported.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let safeSteps = imported.steps.map { step -> WorkflowStep in
            var kind = step.kind
            if case .deliverOutput(let copyText, let saveToDesk, _) = kind {
                // Force-clear foreign export directories on import so imported flows never write outside user intent.
                kind = .deliverOutput(copyTextToPasteboard: copyText, saveToDesk: saveToDesk || !copyText, exportDirectoryPath: nil)
            }
            return WorkflowStep(
                id: UUID(),
                isEnabled: step.isEnabled,
                timeoutSeconds: max(5.0, min(300.0, step.timeoutSeconds)),
                kind: kind
            )
        }
        imported = SerialWorkflowDefinition(
            id: UUID(),
            name: cleanName.isEmpty ? "Imported Flow" : String(cleanName.prefix(80)),
            steps: safeSteps.isEmpty ? [WorkflowStepTemplate.deliverOutput.makeDefaultStep()] : safeSteps,
            failurePolicy: imported.failurePolicy,
            updatedAt: Date(),
            isPinned: false,
            isPinnedToIslandDrop: false,
            iconName: imported.iconName,
            inputSourceMode: imported.inputSourceMode,
            itemErrorPolicy: imported.itemErrorPolicy,
            recipeID: nil
        )
        return (imported, doc.requiredPluginIDs)
    }
}

public enum WorkflowValidationIssue: Equatable, Sendable, Identifiable {
    case invalidWorkflowName
    case noEnabledSteps
    case invalidTimeout(stepID: UUID, stepIndex: Int)
    case emptyOCRLanguages(stepID: UUID, stepIndex: Int)
    case invalidImageParameters(stepID: UUID, stepIndex: Int)
    case unsafeFilenameTemplate(stepID: UUID, stepIndex: Int)
    case unsafeArchiveBaseName(stepID: UUID, stepIndex: Int)
    case missingOutputDestination(stepID: UUID, stepIndex: Int)
    case unsafeExportDirectory(stepID: UUID, stepIndex: Int)
    case incompatibleStepChain(stepID: UUID, stepIndex: Int, required: AssetKind)

    public var id: String {
        switch self {
        case .invalidWorkflowName: "invalidWorkflowName"
        case .noEnabledSteps: "noEnabledSteps"
        case .invalidTimeout(let id, _): "invalidTimeout-\(id.uuidString)"
        case .emptyOCRLanguages(let id, _): "emptyOCRLanguages-\(id.uuidString)"
        case .invalidImageParameters(let id, _): "invalidImageParameters-\(id.uuidString)"
        case .unsafeFilenameTemplate(let id, _): "unsafeFilenameTemplate-\(id.uuidString)"
        case .unsafeArchiveBaseName(let id, _): "unsafeArchiveBaseName-\(id.uuidString)"
        case .missingOutputDestination(let id, _): "missingOutputDestination-\(id.uuidString)"
        case .unsafeExportDirectory(let id, _): "unsafeExportDirectory-\(id.uuidString)"
        case .incompatibleStepChain(let id, _, _): "incompatibleStepChain-\(id.uuidString)"
        }
    }

    public var localizationKey: String {
        switch self {
        case .invalidWorkflowName: "flow.validation.invalidName"
        case .noEnabledSteps: "flow.validation.noSteps"
        case .invalidTimeout: "flow.validation.invalidTimeout"
        case .emptyOCRLanguages: "flow.validation.emptyLanguages"
        case .invalidImageParameters: "flow.validation.invalidImage"
        case .unsafeFilenameTemplate: "flow.validation.unsafeTemplate"
        case .unsafeArchiveBaseName: "flow.validation.unsafeArchiveName"
        case .missingOutputDestination: "flow.validation.missingOutput"
        case .unsafeExportDirectory: "flow.validation.unsafeExportDir"
        case .incompatibleStepChain: "flow.validation.incompatibleChain"
        }
    }
}

public enum WorkflowValidator {
    public static func validate(
        _ workflow: SerialWorkflowDefinition,
        pluginSteps: [RegisteredPluginFlowStep] = []
    ) -> [WorkflowValidationIssue] {
        var issues: [WorkflowValidationIssue] = []

        let trimmedName = workflow.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedName.isEmpty || trimmedName.count > 80 {
            issues.append(.invalidWorkflowName)
        }

        let enabledSteps = workflow.steps.filter(\.isEnabled)
        if enabledSteps.isEmpty {
            issues.append(.noEnabledSteps)
            return issues
        }

        var currentKinds = Set(AssetKind.allCases)

        for (index, step) in enabledSteps.enumerated() {
            if !(1.0...300.0).contains(step.timeoutSeconds) || step.timeoutSeconds.isNaN {
                issues.append(.invalidTimeout(stepID: step.id, stepIndex: index))
            }

            if let required = step.kind.requiredInputKind, !currentKinds.contains(required) {
                issues.append(.incompatibleStepChain(stepID: step.id, stepIndex: index, required: required))
            }

            switch step.kind {
            case .filterItems(let allowedKinds, let minKB, let maxKB, _):
                if allowedKinds.isEmpty {
                    issues.append(.incompatibleStepChain(stepID: step.id, stepIndex: index, required: .file))
                } else if let minKB, let maxKB, minKB > maxKB {
                    issues.append(.invalidImageParameters(stepID: step.id, stepIndex: index))
                }
            case .ocrExtract(let languages, _):
                if languages.isEmpty {
                    issues.append(.emptyOCRLanguages(stepID: step.id, stepIndex: index))
                }
            case .cleanText:
                break
            case .convertImage(_, let quality, let maxDim, _):
                let qualityOK = (0.1...1.0).contains(quality) && !quality.isNaN
                let dimOK = maxDim.map { (64...16_384).contains($0) } ?? true
                if !qualityOK || !dimOK {
                    issues.append(.invalidImageParameters(stepID: step.id, stepIndex: index))
                }
            case .captureSmartRedact, .captureGalleryFrame:
                break
            case .captureStitchImages(_, let spacing):
                if !(0...200).contains(spacing) {
                    issues.append(.invalidImageParameters(stepID: step.id, stepIndex: index))
                }
            case .captureExportPDF(let baseName):
                if !isSafeSingleNameComponent(baseName) {
                    issues.append(.unsafeArchiveBaseName(stepID: step.id, stepIndex: index))
                }
            case .renamePattern(let template):
                if !isSafeSingleNameComponent(template) {
                    issues.append(.unsafeFilenameTemplate(stepID: step.id, stepIndex: index))
                }
            case .bundleZip(let baseName):
                if !isSafeSingleNameComponent(baseName) {
                    issues.append(.unsafeArchiveBaseName(stepID: step.id, stepIndex: index))
                }
            case .deliverOutput(let copyText, let saveToDesk, let exportDir):
                let trimmedDir = (exportDir ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if !copyText && !saveToDesk && trimmedDir.isEmpty {
                    issues.append(.missingOutputDestination(stepID: step.id, stepIndex: index))
                } else if !trimmedDir.isEmpty && !isSafeDirectoryPathSyntax(trimmedDir) {
                    issues.append(.unsafeExportDirectory(stepID: step.id, stepIndex: index))
                }
            case .pluginStep(let pluginID, let stepID, _, _):
                if pluginID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    || stepID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    issues.append(.incompatibleStepChain(stepID: step.id, stepIndex: index, required: .text))
                } else if let desc = pluginSteps.first(where: { $0.pluginID == pluginID && $0.descriptor.id == stepID })?.descriptor {
                    let accepted = desc.acceptedInputKinds
                    if !accepted.isEmpty && currentKinds.isDisjoint(with: accepted) {
                        issues.append(.incompatibleStepChain(stepID: step.id, stepIndex: index, required: accepted.first ?? .file))
                    }
                }
            }

            currentKinds = step.kind.outputKinds(given: currentKinds, pluginSteps: pluginSteps)
        }

        return issues
    }

    public static func isSafeSingleNameComponent(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 80 else { return false }
        guard !trimmed.contains("/"),
              !trimmed.contains("\\"),
              !trimmed.contains(":"),
              !trimmed.contains(".."),
              !trimmed.contains("\0") else {
            return false
        }
        return trimmed != "." && trimmed != ".."
    }

    public static func isSafeDirectoryPathSyntax(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("\0") else { return false }
        let components = (trimmed as NSString).pathComponents
        return !components.contains("..")
    }
}

public enum WorkflowFilenameFormatter {
    public static let availableTokens: [String] = ["{name}", "{date}", "{time}", "{index}", "{sourceApp}"]

    public static func format(
        template: String,
        originalStem: String,
        fileExtension: String,
        sourceApp: String? = nil,
        date: Date = Date(),
        oneBasedIndex: Int
    ) -> String {
        let dateFormatter = DateFormatter()
        dateFormatter.locale = Locale(identifier: "en_US_POSIX")
        dateFormatter.dateFormat = "yyyyMMdd"
        let dateToken = dateFormatter.string(from: date)

        let timeFormatter = DateFormatter()
        timeFormatter.locale = Locale(identifier: "en_US_POSIX")
        timeFormatter.dateFormat = "HHmmss"
        let timeToken = timeFormatter.string(from: date)

        let indexToken = String(format: "%02d", max(1, oneBasedIndex))
        let safeOriginal = sanitizeComponent(originalStem, fallback: "item")
        let safeApp = sanitizeComponent(sourceApp ?? "weave", fallback: "weave")

        var rendered = template
            .replacingOccurrences(of: "{name}", with: safeOriginal)
            .replacingOccurrences(of: "{date}", with: dateToken)
            .replacingOccurrences(of: "{time}", with: timeToken)
            .replacingOccurrences(of: "{index}", with: indexToken)
            .replacingOccurrences(of: "{sourceApp}", with: safeApp)
        rendered = sanitizeComponent(rendered, fallback: "weave_\(indexToken)")

        let cleanExt = ManagedBlobStore.sanitizeExtension(fileExtension)
        if cleanExt.isEmpty {
            return rendered
        }
        return rendered
    }

    private static func sanitizeComponent(_ raw: String, fallback: String) -> String {
        let cleaned = raw
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: "\\", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .replacingOccurrences(of: "..", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? fallback : String(cleaned.prefix(80))
    }
}

/// Decoupled descriptor for ubiquitous 1-click Flow execution from Desk, Clipboard, Golden Weft, and Capture (`FLOW-P1-07`, `BKD-03`).
public struct FlowQuickRunDescriptor: Identifiable, Sendable, Equatable, Hashable {
    public let id: UUID
    public let name: String
    public let iconName: String
    public let isPinned: Bool

    public init(id: UUID, name: String, iconName: String = "flow", isPinned: Bool = false) {
        self.id = id
        self.name = name
        self.iconName = iconName
        self.isPinned = isPinned
    }
}
