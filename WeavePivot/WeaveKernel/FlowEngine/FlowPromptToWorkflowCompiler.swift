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

// MARK: - Prompt-to-Flow Deterministic Workflow Compiler (`FLOW-P3-02`)

public struct FlowPromptCompilationResult: Sendable, Equatable {
    public let workflow: SerialWorkflowDefinition
    public let validationIssues: [WorkflowValidationIssue]
    public let usedAppleIntelligence: Bool
    public let availability: ClipboardIntelligenceAvailability
    public let recognizedStepCount: Int
    public let notes: [String]

    public var isValid: Bool {
        validationIssues.isEmpty
    }

    public init(
        workflow: SerialWorkflowDefinition,
        validationIssues: [WorkflowValidationIssue],
        usedAppleIntelligence: Bool,
        availability: ClipboardIntelligenceAvailability,
        recognizedStepCount: Int,
        notes: [String] = []
    ) {
        self.workflow = workflow
        self.validationIssues = validationIssues
        self.usedAppleIntelligence = usedAppleIntelligence
        self.availability = availability
        self.recognizedStepCount = recognizedStepCount
        self.notes = notes
    }
}

/// Compiles a single Chinese or English sentence into a native, auditable, strictly offline
/// `SerialWorkflowDefinition` using ONLY registered core & plugin operators (`FLOW-P3-02`).
/// Repeat executions of the resulting workflow run deterministically with zero LLM overhead.
public enum FlowPromptToWorkflowCompiler {
    private static let disallowedPromptTemplates: Set<String> = ["deliverOutput", "externalTool"]

    public static func compile(
        prompt: String,
        availablePluginSteps: [RegisteredPluginFlowStep] = [],
        aiService: any FlowOnDeviceAIProviding = FlowOnDeviceAIService(),
        onDeviceAIEnabled: Bool = true,
        defaultTimeout: Double = 30.0
    ) async -> FlowPromptCompilationResult {
        let trimmedPrompt = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let availability = aiService.availability(enabledByUser: onDeviceAIEnabled)
        let clampedTimeout = max(5.0, min(300.0, defaultTimeout))
        let catalog = buildCatalog(availablePluginSteps: availablePluginSteps)

        var resolvedSteps: [WorkflowStep] = []
        var usedAI = false
        var suggestedTitle = ""
        var notes: [String] = []

        // Tier 1: On-device FoundationModels draft -> strictly filtered through registered operator allowlist.
        if !trimmedPrompt.isEmpty, onDeviceAIEnabled, availability.usesAppleIntelligence {
            let synthesis = await aiService.synthesizeWorkflowDraft(
                prompt: trimmedPrompt,
                catalog: catalog,
                enabledByUser: true
            )
            if synthesis.usedAppleIntelligence {
                let mapped = mapAllowlistedDrafts(
                    synthesis.steps,
                    availablePluginSteps: availablePluginSteps,
                    prompt: trimmedPrompt,
                    defaultTimeout: clampedTimeout,
                    rejectedNotes: &notes
                )
                if !mapped.isEmpty {
                    resolvedSteps = mapped
                    usedAI = true
                    suggestedTitle = synthesis.suggestedName
                }
            }
        }

        // Tier 2: Deterministic bilingual CN/EN clause compiler (zero external calls, works on every Mac).
        if resolvedSteps.isEmpty {
            resolvedSteps = compileDeterministically(
                prompt: trimmedPrompt,
                availablePluginSteps: availablePluginSteps,
                defaultTimeout: clampedTimeout
            )
        }

        let normalized = normalizeAndAnchorChain(
            resolvedSteps,
            prompt: trimmedPrompt,
            defaultTimeout: clampedTimeout
        )
        let recognizedCount = normalized.filter { !$0.kind.isDeliveryStep }.count

        let workflowName = resolveWorkflowName(
            suggested: suggestedTitle,
            prompt: trimmedPrompt,
            steps: normalized
        )
        let primaryIcon = normalized.first(where: { !$0.kind.isDeliveryStep })?.kind.template.iconName ?? "promptFlow"
        let workflow = SerialWorkflowDefinition(
            id: UUID(),
            name: workflowName,
            steps: normalized,
            failurePolicy: .stopAndKeepCompleted,
            updatedAt: Date(),
            isPinned: false,
            isPinnedToIslandDrop: false,
            iconName: primaryIcon,
            inputSourceMode: inferInputSourceMode(from: trimmedPrompt),
            itemErrorPolicy: .stopWorkflow,
            recipeID: nil
        )
        let issues = WorkflowValidator.validate(workflow, pluginSteps: availablePluginSteps)
        return FlowPromptCompilationResult(
            workflow: workflow,
            validationIssues: issues,
            usedAppleIntelligence: usedAI,
            availability: availability,
            recognizedStepCount: recognizedCount,
            notes: notes
        )
    }

    // MARK: - Catalog & Strict Allowlist Mapping

    private static func buildCatalog(availablePluginSteps: [RegisteredPluginFlowStep]) -> [FlowPromptCatalogEntry] {
        var entries: [FlowPromptCatalogEntry] = []
        for template in WorkflowStepTemplate.builtInTemplates where !disallowedPromptTemplates.contains(template.rawValue) {
            entries.append(
                FlowPromptCatalogEntry(
                    stepKey: "core.\(template.rawValue)",
                    title: template.rawValue,
                    keywords: template.keywords
                )
            )
        }
        for registered in availablePluginSteps {
            entries.append(
                FlowPromptCatalogEntry(
                    stepKey: "plugin.\(registered.pluginID)::\(registered.descriptor.id)",
                    title: registered.descriptor.titleKey,
                    keywords: registered.descriptor.keywords
                )
            )
        }
        return entries
    }

    private static func mapAllowlistedDrafts(
        _ drafts: [FlowPromptStepDraft],
        availablePluginSteps: [RegisteredPluginFlowStep],
        prompt: String,
        defaultTimeout: Double,
        rejectedNotes: inout [String]
    ) -> [WorkflowStep] {
        var mapped: [WorkflowStep] = []
        for draft in drafts {
            let key = draft.stepKey.trimmingCharacters(in: .whitespacesAndNewlines)
            if key == "core.externalTool" || key == "externalTool" {
                rejectedNotes.append("blocked:externalTool")
                continue
            }
            if key == "core.deliverOutput" {
                continue
            }
            if key.hasPrefix("core.") {
                let raw = String(key.dropFirst("core.".count))
                guard !disallowedPromptTemplates.contains(raw),
                      let template = WorkflowStepTemplate(rawValue: raw) else {
                    rejectedNotes.append("unknown:\(key)")
                    continue
                }
                mapped.append(customizedStep(for: template, prompt: prompt, hint: draft.parameters["formatHint"] ?? "", defaultTimeout: defaultTimeout))
                continue
            }
            if key.hasPrefix("plugin.") {
                let rest = String(key.dropFirst("plugin.".count))
                let parts = rest.components(separatedBy: "::")
                guard parts.count == 2,
                      let pluginStep = availablePluginSteps.first(where: { $0.pluginID == parts[0] && $0.descriptor.id == parts[1] }) else {
                    rejectedNotes.append("unknown:\(key)")
                    continue
                }
                mapped.append(makePluginWorkflowStep(pluginStep, defaultTimeout: defaultTimeout))
                continue
            }
            rejectedNotes.append("unknown:\(key)")
        }
        return mapped
    }

    // MARK: - Deterministic Bilingual Compiler

    private static func compileDeterministically(
        prompt: String,
        availablePluginSteps: [RegisteredPluginFlowStep],
        defaultTimeout: Double
    ) -> [WorkflowStep] {
        let lower = prompt.lowercased()

        // Split into ordered clauses using natural language sequence connectors.
        let clauses = splitSequentialClauses(prompt)
        var steps: [WorkflowStep] = []

        func appendUniqueTemplate(_ template: WorkflowStepTemplate, clause: String) {
            let step = customizedStep(for: template, prompt: clause, hint: lower, defaultTimeout: defaultTimeout)
            if let last = steps.last, last.kind.template == template {
                return
            }
            steps.append(step)
        }

        // Check conditional routing intent first (e.g. "大于500KB压缩为HEIC")
        if let thresholdKB = extractKBThreshold(from: lower),
           lower.contains("大于") || lower.contains("超过") || lower.contains("if") || lower.contains(">") {
            let format = inferImageFormat(from: lower) ?? .heic
            let maxDim = inferMaxPixelDimension(from: lower) ?? 1920
            steps.append(WorkflowStep(
                timeoutSeconds: max(defaultTimeout, 45),
                kind: .conditionalBranch(
                    condition: .byteSizeAtLeastKB(thresholdKB),
                    thenSteps: [
                        WorkflowStep(
                            timeoutSeconds: defaultTimeout,
                            kind: .convertImage(format: format, compressionQuality: 0.82, maxPixelDimension: maxDim, stripMetadata: true)
                        )
                    ],
                    elseSteps: [],
                    elsePassthrough: true
                )
            ))
        }

        // Check parallel tee intent (e.g. "同时识字和装裱" / "ocr and frame both")
        if (lower.contains("同时") || lower.contains("分流") || lower.contains("并行") || lower.contains("both"))
            && (lower.contains("ocr") || lower.contains("识字") || lower.contains("文字"))
            && (lower.contains("装裱") || lower.contains("打码") || lower.contains("frame") || lower.contains("redact")) {
            steps.append(WorkflowStepTemplate.splitTee.makeDefaultStep(timeoutSeconds: max(defaultTimeout, 45)))
            return steps
        }

        for clause in clauses {
            let cLower = clause.lowercased()
            var matchedClause = false

            if containsAny(cLower, ["ocr", "识字", "提取文字", "识别文字", "截图文字", "recognize text", "extract text"]) {
                appendUniqueTemplate(.ocrExtract, clause: clause)
                matchedClause = true
            }
            if containsAny(cLower, ["json", "csv", "结构化", "字段", "表格", "extract structured", "extract json", "extract csv"]) {
                let fmt: FlowAIStructuredFormat = cLower.contains("csv") ? .csv : .json
                steps.append(WorkflowStep(
                    timeoutSeconds: max(defaultTimeout, 45),
                    kind: .onDeviceAI(task: .extractStructured, instruction: "", outputFormat: fmt)
                ))
                matchedClause = true
            } else if containsAny(cLower, ["摘要", "总结", "概括", "提炼", "summarize", "summary"]) {
                steps.append(WorkflowStep(
                    timeoutSeconds: max(defaultTimeout, 45),
                    kind: .onDeviceAI(task: .summarize, instruction: "", outputFormat: .json)
                ))
                matchedClause = true
            } else if containsAny(cLower, ["智能命名", "语义命名", "生成标签", "打标签", "name and tag", "semantic tag", "smart name"]) {
                steps.append(WorkflowStep(
                    timeoutSeconds: max(defaultTimeout, 45),
                    kind: .onDeviceAI(task: .semanticNameAndTag, instruction: "", outputFormat: .json)
                ))
                matchedClause = true
            } else if containsAny(cLower, ["日志脱敏", "敏感脱敏", "文本脱敏", "语义脱敏", "去隐私", "redact text", "redact log", "scrub secret", "pii"]) {
                if let textRedactPlugin = availablePluginSteps.first(where: { $0.descriptor.id == "toolbox.textRedact" }),
                   !cLower.contains("ai") && !cLower.contains("语义") {
                    steps.append(makePluginWorkflowStep(textRedactPlugin, defaultTimeout: defaultTimeout))
                } else {
                    steps.append(WorkflowStep(
                        timeoutSeconds: max(defaultTimeout, 45),
                        kind: .onDeviceAI(task: .semanticRedact, instruction: "", outputFormat: .json)
                    ))
                }
                matchedClause = true
            }
            if containsAny(cLower, ["打码", "马赛克", "隐私遮盖", "人脸遮盖", "mosaic", "blur face", "smart redact"]) {
                appendUniqueTemplate(.captureSmartRedact, clause: clause)
                matchedClause = true
            }
            if containsAny(cLower, ["装裱", "画框", "宋瓷", "frame", "mockup", "gallery"]) {
                appendUniqueTemplate(.captureGalleryFrame, clause: clause)
                matchedClause = true
            }
            if containsAny(cLower, ["拼接", "长图", "拼图", "stitch"]) {
                appendUniqueTemplate(.captureStitchImages, clause: clause)
                matchedClause = true
            }
            if containsAny(cLower, ["pdf"]) {
                appendUniqueTemplate(.captureExportPDF, clause: clause)
                matchedClause = true
            }
            if containsAny(cLower, ["exif", "定位信息", "抹除定位", "清除元数据", "元数据", "metadata"]) {
                if let exifPlugin = availablePluginSteps.first(where: { $0.descriptor.id == "toolbox.exifScrub" }) {
                    steps.append(makePluginWorkflowStep(exifPlugin, defaultTimeout: defaultTimeout))
                } else {
                    appendUniqueTemplate(.convertImage, clause: clause + " strip")
                }
                matchedClause = true
            }
            if containsAny(cLower, ["压缩", "转heic", "转png", "转jpeg", "转jpg", "转tiff", "缩放", "改格式", "compress", "resize", "convert", "heic", "tiff", "png", "jpeg", "jpg"]),
               !containsAny(cLower, ["zip", "压缩包", "归档", "打包"]) {
                appendUniqueTemplate(.convertImage, clause: clause)
                matchedClause = true
            }
            if containsAny(cLower, ["清洗", "去换行", "去空行", "整理文本", "clean text", "trim", "line wrap"]) {
                appendUniqueTemplate(.cleanText, clause: clause)
                matchedClause = true
            }
            if containsAny(cLower, ["翻译", "译成", "译为", "双语", "中译英", "英译中", "translate", "bilingual"]) {
                appendUniqueTemplate(.translateText, clause: clause)
                matchedClause = true
            }
            if containsAny(cLower, ["重命名", "改名", "rename"]) && !cLower.contains("智能命名") {
                appendUniqueTemplate(.renamePattern, clause: clause)
                matchedClause = true
            }
            if containsAny(cLower, ["zip", "打包", "归档", "压缩包", "bundle", "archive"]) {
                appendUniqueTemplate(.bundleZip, clause: clause)
                matchedClause = true
            }

            if !matchedClause {
                if let matchedPlugin = matchPluginStep(clause: cLower, availablePluginSteps: availablePluginSteps) {
                    steps.append(makePluginWorkflowStep(matchedPlugin, defaultTimeout: defaultTimeout))
                }
            }
        }

        if steps.isEmpty {
            // Safe fallback: if prompt mentions screenshot/image, start with OCR; else cleanText.
            if containsAny(lower, ["图", "截图", "照片", "image", "photo", "screenshot"]) {
                steps.append(WorkflowStepTemplate.ocrExtract.makeDefaultStep(timeoutSeconds: defaultTimeout))
            } else {
                steps.append(WorkflowStepTemplate.cleanText.makeDefaultStep(timeoutSeconds: defaultTimeout))
            }
        }
        return steps
    }

    private static func customizedStep(
        for template: WorkflowStepTemplate,
        prompt: String,
        hint: String,
        defaultTimeout: Double
    ) -> WorkflowStep {
        let lower = (prompt + " " + hint).lowercased()
        switch template {
        case .convertImage:
            let fmt = inferImageFormat(from: lower) ?? .heic
            let maxDim = inferMaxPixelDimension(from: lower) ?? 1920
            let strip = lower.contains("exif") || lower.contains("strip") || lower.contains("去") || lower.contains("隐私")
            return WorkflowStep(
                timeoutSeconds: defaultTimeout,
                kind: .convertImage(format: fmt, compressionQuality: 0.85, maxPixelDimension: maxDim, stripMetadata: strip)
            )
        case .translateText:
            let mode: OfflineTranslationOutputMode = (lower.contains("双语") || lower.contains("bilingual")) ? .bilingual : .translatedOnly
            let target: String
            if lower.contains("中译英") || lower.contains("译成英") || lower.contains("译为英") || lower.contains("to english") || lower.contains("英文") {
                target = "en"
            } else if lower.contains("英译中") || lower.contains("译成中") || lower.contains("译为中") || lower.contains("to chinese") || lower.contains("中文") {
                target = "zh-Hans"
            } else if lower.contains("日文") || lower.contains("日语") || lower.contains("japanese") {
                target = "ja"
            } else if lower.contains("韩文") || lower.contains("韩语") || lower.contains("korean") {
                target = "ko"
            } else {
                target = "auto"
            }
            return WorkflowStep(
                timeoutSeconds: max(defaultTimeout, 30),
                kind: .translateText(sourceLanguage: "auto", targetLanguage: target, outputMode: mode)
            )
        case .onDeviceAI:
            let task: FlowAITaskKind
            if lower.contains("json") || lower.contains("csv") || lower.contains("extract") || lower.contains("提取") {
                task = .extractStructured
            } else if lower.contains("redact") || lower.contains("脱敏") {
                task = .semanticRedact
            } else if lower.contains("name") || lower.contains("tag") || lower.contains("命名") || lower.contains("标签") {
                task = .semanticNameAndTag
            } else {
                task = .summarize
            }
            let fmt: FlowAIStructuredFormat = lower.contains("csv") ? .csv : .json
            return WorkflowStep(
                timeoutSeconds: max(defaultTimeout, 45),
                kind: .onDeviceAI(task: task, instruction: "", outputFormat: fmt)
            )
        default:
            return template.makeDefaultStep(timeoutSeconds: defaultTimeout)
        }
    }

    private static func makePluginWorkflowStep(
        _ registered: RegisteredPluginFlowStep,
        defaultTimeout: Double
    ) -> WorkflowStep {
        var defaults: [String: PluginSettingValue] = [:]
        for field in registered.descriptor.parameters {
            switch field.control {
            case .toggle(let flag): defaults[field.id] = .bool(flag)
            case .segmented(_, let def), .dropdown(_, let def): defaults[field.id] = .string(def)
            case .text(_, let def, _), .templateText(_, let def, _): defaults[field.id] = .string(def)
            case .slider(_, _, _, _, let def): defaults[field.id] = .double(def)
            case .multiSelect(_, let defs): defaults[field.id] = .stringList(defs)
            case .folderPicker: defaults[field.id] = .string("")
            case .permissionLink, .secret: break
            }
        }
        return WorkflowStep(
            timeoutSeconds: defaultTimeout,
            kind: .pluginStep(
                pluginID: registered.pluginID,
                stepID: registered.descriptor.id,
                title: registered.descriptor.id,
                parameters: defaults
            )
        )
    }

    private static func normalizeAndAnchorChain(
        _ steps: [WorkflowStep],
        prompt: String,
        defaultTimeout: Double
    ) -> [WorkflowStep] {
        var out = steps.filter { !$0.kind.isDeliveryStep }
        let lower = prompt.lowercased()

        // Ensure valid AssetKind pipeline: if the user mentions screenshots/images AND the first step
        // requires `.text`, prepend `.ocrExtract` automatically so image -> text chains stay valid.
        if let first = out.first,
           first.kind.requiredInputKind == .text,
           containsAny(lower, ["图", "截图", "照片", "image", "photo", "screenshot"]) {
            out.insert(WorkflowStepTemplate.ocrExtract.makeDefaultStep(timeoutSeconds: defaultTimeout), at: 0)
        }

        // Remove later incompatible steps only if a preceding step already narrowed AssetKind incompatibly.
        var filtered: [WorkflowStep] = []
        var currentKinds = Set(AssetKind.allCases)
        for step in out {
            if let req = step.kind.requiredInputKind, !currentKinds.contains(req) {
                if req == .text && currentKinds.contains(.image) {
                    let ocr = WorkflowStepTemplate.ocrExtract.makeDefaultStep(timeoutSeconds: defaultTimeout)
                    filtered.append(ocr)
                    currentKinds = ocr.kind.outputKinds(given: currentKinds)
                } else {
                    continue
                }
            }
            filtered.append(step)
            currentKinds = step.kind.outputKinds(given: currentKinds)
        }

        if filtered.isEmpty {
            filtered.append(WorkflowStepTemplate.cleanText.makeDefaultStep(timeoutSeconds: defaultTimeout))
        }

        let wantsCopy = containsAny(lower, ["剪贴板", "复制", "clipboard", "copy", "pasteboard"])
        let explicitlySkipsDesk = containsAny(lower, ["仅复制", "只复制", "不保存", "only copy", "clipboard only"])
        let wantsSave = containsAny(lower, ["织台", "保存", "desk", "save"]) || !explicitlySkipsDesk
        let finalCopyText = wantsCopy || currentKinds == [.text]
        let anchor = WorkflowStep(
            timeoutSeconds: min(defaultTimeout, 15),
            kind: .deliverOutput(
                copyTextToPasteboard: finalCopyText,
                saveToDesk: wantsSave || !finalCopyText,
                exportDirectoryPath: nil
            )
        )
        filtered.append(anchor)
        return filtered
    }

    // MARK: - Helpers

    private static func splitSequentialClauses(_ prompt: String) -> [String] {
        var normalized = prompt
        for sep in ["->", "→", "；", ";", "，", ",", "。", "然后", "接着", "再把", "随后", "并且", " then ", " and then "] {
            normalized = normalized.replacingOccurrences(of: sep, with: "|")
        }
        let parts = normalized
            .components(separatedBy: "|")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return parts.isEmpty ? [prompt] : parts
    }

    private static func containsAny(_ haystack: String, _ needles: [String]) -> Bool {
        needles.contains { haystack.contains($0) }
    }

    private static func inferImageFormat(from lower: String) -> ImageOutputFormat? {
        if lower.contains("heic") { return .heic }
        if lower.contains("tiff") || lower.contains("tif") { return .tiff }
        if lower.contains("jpeg") || lower.contains("jpg") { return .jpeg }
        if lower.contains("png") { return .png }
        return nil
    }

    private static func inferMaxPixelDimension(from lower: String) -> Int? {
        guard let regex = try? NSRegularExpression(pattern: #"(\d{3,4})\s?(?:px|像素)?"#) else { return nil }
        let ns = lower as NSString
        for match in regex.matches(in: lower, range: NSRange(location: 0, length: ns.length)) {
            let sub = ns.substring(with: match.range(at: 1))
            if let px = Int(sub), (256...4096).contains(px) {
                return px
            }
        }
        return nil
    }

    private static func extractKBThreshold(from lower: String) -> Int? {
        guard let regex = try? NSRegularExpression(pattern: #"(\d{2,5})\s?kb"#, options: [.caseInsensitive]) else {
            return nil
        }
        let ns = lower as NSString
        if let match = regex.firstMatch(in: lower, range: NSRange(location: 0, length: ns.length)) {
            let sub = ns.substring(with: match.range(at: 1))
            if let kb = Int(sub), kb > 0 { return kb }
        }
        return nil
    }

    private static func matchPluginStep(
        clause lower: String,
        availablePluginSteps: [RegisteredPluginFlowStep]
    ) -> RegisteredPluginFlowStep? {
        availablePluginSteps.first { reg in
            let tokens = reg.descriptor.keywords
                .lowercased()
                .components(separatedBy: .whitespacesAndNewlines)
                .filter { $0.count >= 2 }
            return tokens.contains { lower.contains($0) }
        }
    }

    private static func inferInputSourceMode(from prompt: String) -> WorkflowInputSourceMode {
        let lower = prompt.lowercased()
        if containsAny(lower, ["从剪贴板", "最近剪贴板", "latest clipboard", "from clipboard"]) {
            return .latestClipboard
        }
        return .explicitOrSelected
    }

    private static func resolveWorkflowName(
        suggested: String,
        prompt: String,
        steps: [WorkflowStep]
    ) -> String {
        let cleanSuggested = suggested.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanSuggested.isEmpty {
            return String(cleanSuggested.prefix(48))
        }
        let cleanPrompt = prompt
            .components(separatedBy: .newlines)
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanPrompt.isEmpty {
            return String(cleanPrompt.prefix(36))
        }
        let nonDelivery = steps.first(where: { !$0.kind.isDeliveryStep })?.kind.template.rawValue ?? "Flow"
        return "Flow · \(nonDelivery)"
    }
}
