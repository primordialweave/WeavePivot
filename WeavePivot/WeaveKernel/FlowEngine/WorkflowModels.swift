import Foundation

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

public enum WorkflowStepTemplate: String, CaseIterable, Sendable, Identifiable {
    case ocrExtract
    case cleanText
    case convertImage
    case renamePattern
    case bundleZip
    case deliverOutput

    public var id: String { rawValue }

    public var localizationKey: String {
        switch self {
        case .ocrExtract: "flow.step.kind.ocrExtract"
        case .cleanText: "flow.step.kind.cleanText"
        case .convertImage: "flow.step.kind.convertImage"
        case .renamePattern: "flow.step.kind.renamePattern"
        case .bundleZip: "flow.step.kind.bundleZip"
        case .deliverOutput: "flow.step.kind.deliverOutput"
        }
    }

    public func makeDefaultStep() -> WorkflowStep {
        let kind: WorkflowStepKind = switch self {
        case .ocrExtract:
            .ocrExtract(languages: [.zhHans, .enUS], cleanLineWraps: true)
        case .cleanText:
            .cleanText(mergeLineWraps: true, trimWhitespace: true, collapseBlankLines: true)
        case .convertImage:
            .convertImage(format: .png, compressionQuality: 0.85, maxPixelDimension: 1920, stripMetadata: false)
        case .renamePattern:
            .renamePattern(template: "weave_{date}_{index}")
        case .bundleZip:
            .bundleZip(archiveBaseName: "WeavePivot-Workflow")
        case .deliverOutput:
            .deliverOutput(copyTextToPasteboard: false, saveToDesk: true, exportDirectoryPath: nil)
        }
        return WorkflowStep(isEnabled: true, timeoutSeconds: 30.0, kind: kind)
    }
}

public enum WorkflowStepKind: Codable, Sendable, Equatable {
    case ocrExtract(languages: [OCRLanguageOption], cleanLineWraps: Bool)
    case cleanText(mergeLineWraps: Bool, trimWhitespace: Bool, collapseBlankLines: Bool)
    case convertImage(format: ImageOutputFormat, compressionQuality: Double, maxPixelDimension: Int?, stripMetadata: Bool)
    case renamePattern(template: String)
    case bundleZip(archiveBaseName: String)
    case deliverOutput(copyTextToPasteboard: Bool, saveToDesk: Bool, exportDirectoryPath: String?)

    public var template: WorkflowStepTemplate {
        switch self {
        case .ocrExtract: .ocrExtract
        case .cleanText: .cleanText
        case .convertImage: .convertImage
        case .renamePattern: .renamePattern
        case .bundleZip: .bundleZip
        case .deliverOutput: .deliverOutput
        }
    }

    public var requiredInputKind: AssetKind? {
        switch self {
        case .ocrExtract, .convertImage: .image
        case .cleanText: .text
        case .renamePattern, .bundleZip, .deliverOutput: nil
        }
    }

    public func outputKinds(given inputKinds: Set<AssetKind>) -> Set<AssetKind> {
        switch self {
        case .ocrExtract, .cleanText: [.text]
        case .convertImage: [.image]
        case .bundleZip: [.file]
        case .renamePattern, .deliverOutput: inputKinds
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

    public init(
        id: UUID = UUID(),
        name: String,
        steps: [WorkflowStep],
        failurePolicy: WorkflowFailurePolicy = .stopAndKeepCompleted,
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.steps = steps
        self.failurePolicy = failurePolicy
        self.updatedAt = updatedAt
    }

    public mutating func appendStep(_ step: WorkflowStep) {
        steps.append(step)
        updatedAt = Date()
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

    public mutating func updateStep(_ updated: WorkflowStep) {
        guard let idx = steps.firstIndex(where: { $0.id == updated.id }) else { return }
        steps[idx] = updated
        updatedAt = Date()
    }

    /// Three editable starter V0.3 serial workflows (`FLOW-02`, `PROTO-FLOW-02`).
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
                failurePolicy: .stopAndKeepCompleted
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
                failurePolicy: .stopAndKeepCompleted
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
                failurePolicy: .stopAndKeepCompleted
            )
        ]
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
    public static func validate(_ workflow: SerialWorkflowDefinition) -> [WorkflowValidationIssue] {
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
            }

            currentKinds = step.kind.outputKinds(given: currentKinds)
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
    public static func format(
        template: String,
        originalStem: String,
        fileExtension: String,
        date: Date = Date(),
        oneBasedIndex: Int
    ) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd"
        let dateToken = formatter.string(from: date)
        let indexToken = String(format: "%02d", max(1, oneBasedIndex))
        let safeOriginal = sanitizeComponent(originalStem, fallback: "item")

        var rendered = template
            .replacingOccurrences(of: "{name}", with: safeOriginal)
            .replacingOccurrences(of: "{date}", with: dateToken)
            .replacingOccurrences(of: "{index}", with: indexToken)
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
