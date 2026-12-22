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

// MARK: - Portable `.weaveflow` Recipe Export / Permission Diff Security Review (`FLOW-P1-02`, `FLOW-P2-01`, `FLOW-P3-03`)

public enum FlowImportRiskLevel: String, Codable, Sendable, Equatable {
    case standard
    case elevated
    case high
}

public struct WeaveFlowImportReview: Sendable, Equatable, Identifiable {
    public let id: UUID
    public let sourceSchemaVersion: Int
    public let exportedAt: Date
    public let sanitizedWorkflow: SerialWorkflowDefinition
    public let requiredPluginIDs: [String]
    public let missingPluginIDs: [String]
    public let disabledPluginIDs: [String]
    public let declaredCapabilities: [String]
    public let usesClipboardExpression: Bool
    public let usesOnDeviceAI: Bool
    public let usesExternalExtension: Bool
    public let strippedExportPathCount: Int
    public let clearedExternalCommandCount: Int
    public let stepCount: Int
    public let riskLevel: FlowImportRiskLevel

    public init(
        id: UUID = UUID(),
        sourceSchemaVersion: Int,
        exportedAt: Date,
        sanitizedWorkflow: SerialWorkflowDefinition,
        requiredPluginIDs: [String],
        missingPluginIDs: [String],
        disabledPluginIDs: [String],
        declaredCapabilities: [String],
        usesClipboardExpression: Bool,
        usesOnDeviceAI: Bool,
        usesExternalExtension: Bool,
        strippedExportPathCount: Int,
        clearedExternalCommandCount: Int,
        stepCount: Int,
        riskLevel: FlowImportRiskLevel
    ) {
        self.id = id
        self.sourceSchemaVersion = sourceSchemaVersion
        self.exportedAt = exportedAt
        self.sanitizedWorkflow = sanitizedWorkflow
        self.requiredPluginIDs = requiredPluginIDs
        self.missingPluginIDs = missingPluginIDs
        self.disabledPluginIDs = disabledPluginIDs
        self.declaredCapabilities = declaredCapabilities
        self.usesClipboardExpression = usesClipboardExpression
        self.usesOnDeviceAI = usesOnDeviceAI
        self.usesExternalExtension = usesExternalExtension
        self.strippedExportPathCount = strippedExportPathCount
        self.clearedExternalCommandCount = clearedExternalCommandCount
        self.stepCount = stepCount
        self.riskLevel = riskLevel
    }
}

public struct WeaveFlowExportDocument: Codable, Sendable, Equatable {
    public static let currentSchemaVersion = 3

    public let schemaVersion: Int
    public let exportedAt: Date
    public let workflow: SerialWorkflowDefinition
    public let requiredPluginIDs: [String]
    public let declaredCapabilities: [String]
    public let usesClipboardExpression: Bool
    public let usesOnDeviceAI: Bool
    public let usesExternalExtension: Bool

    enum CodingKeys: String, CodingKey {
        case schemaVersion
        case exportedAt
        case workflow
        case requiredPluginIDs
        case declaredCapabilities
        case usesClipboardExpression
        case usesOnDeviceAI
        case usesExternalExtension
    }

    public init(
        workflow: SerialWorkflowDefinition,
        exportedAt: Date = Date(),
        pluginCapabilitiesByID: [String: [PluginCapability]] = [:]
    ) {
        self.schemaVersion = Self.currentSchemaVersion
        self.exportedAt = exportedAt
        // Never export local filesystem export paths, host-specific profile bindings, or host external command UUIDs.
        var sanitized = workflow
        sanitized.workspaceProfileIDs = []
        sanitized.steps = Self.sanitizeSteps(workflow.steps, assignFreshIDs: false).steps
        self.workflow = sanitized

        let inspection = Self.inspectSteps(sanitized.steps, pluginCapabilitiesByID: pluginCapabilitiesByID)
        self.requiredPluginIDs = inspection.requiredPluginIDs
        self.declaredCapabilities = inspection.declaredCapabilities
        self.usesClipboardExpression = inspection.usesClipboardExpression
        self.usesOnDeviceAI = inspection.usesOnDeviceAI
        self.usesExternalExtension = inspection.usesExternalExtension
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        self.exportedAt = try c.decodeIfPresent(Date.self, forKey: .exportedAt) ?? Date()
        self.workflow = try c.decode(SerialWorkflowDefinition.self, forKey: .workflow)
        self.requiredPluginIDs = try c.decodeIfPresent([String].self, forKey: .requiredPluginIDs) ?? []
        self.declaredCapabilities = try c.decodeIfPresent([String].self, forKey: .declaredCapabilities) ?? []
        self.usesClipboardExpression = try c.decodeIfPresent(Bool.self, forKey: .usesClipboardExpression) ?? false
        self.usesOnDeviceAI = try c.decodeIfPresent(Bool.self, forKey: .usesOnDeviceAI) ?? false
        self.usesExternalExtension = try c.decodeIfPresent(Bool.self, forKey: .usesExternalExtension) ?? false
    }

    struct StepSanitizationReport {
        var steps: [WorkflowStep]
        var strippedExportPathCount: Int
        var clearedExternalCommandCount: Int
    }

    private static func sanitizeSteps(_ steps: [WorkflowStep], assignFreshIDs: Bool) -> StepSanitizationReport {
        var strippedPaths = 0
        var clearedCommands = 0
        let mapped: [WorkflowStep] = steps.map { step in
            let safeKind: WorkflowStepKind
            switch step.kind {
            case .deliverOutput(let copyText, let saveToDesk, let rawExportDir):
                if let rawExportDir, !rawExportDir.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    strippedPaths += 1
                }
                safeKind = .deliverOutput(copyTextToPasteboard: copyText, saveToDesk: saveToDesk || !copyText, exportDirectoryPath: nil)
            case .conditionalBranch(let condition, let thenSteps, let elseSteps, let elsePassthrough):
                let tReport = sanitizeSteps(thenSteps, assignFreshIDs: assignFreshIDs)
                let eReport = sanitizeSteps(elseSteps, assignFreshIDs: assignFreshIDs)
                strippedPaths += tReport.strippedExportPathCount + eReport.strippedExportPathCount
                clearedCommands += tReport.clearedExternalCommandCount + eReport.clearedExternalCommandCount
                safeKind = .conditionalBranch(
                    condition: condition,
                    thenSteps: tReport.steps,
                    elseSteps: eReport.steps,
                    elsePassthrough: elsePassthrough
                )
            case .splitTee(let primarySteps, let secondarySteps):
                let pReport = sanitizeSteps(primarySteps, assignFreshIDs: assignFreshIDs)
                let sReport = sanitizeSteps(secondarySteps, assignFreshIDs: assignFreshIDs)
                strippedPaths += pReport.strippedExportPathCount + sReport.strippedExportPathCount
                clearedCommands += pReport.clearedExternalCommandCount + sReport.clearedExternalCommandCount
                safeKind = .splitTee(
                    primarySteps: pReport.steps,
                    secondarySteps: sReport.steps
                )
            default:
                safeKind = sanitizeExternalStepKindIfNeeded(step.kind, clearedCount: &clearedCommands)
            }
            return WorkflowStep(
                id: assignFreshIDs ? UUID() : step.id,
                isEnabled: step.isEnabled,
                timeoutSeconds: max(5.0, min(300.0, step.timeoutSeconds)),
                kind: safeKind
            )
        }
        return StepSanitizationReport(
            steps: mapped,
            strippedExportPathCount: strippedPaths,
            clearedExternalCommandCount: clearedCommands
        )
    }

    private static func sanitizeExternalStepKindIfNeeded(
        _ kind: WorkflowStepKind,
        clearedCount: inout Int
    ) -> WorkflowStepKind {
        kind.sanitizingExternalCommandBindings(clearedCount: &clearedCount)
    }

    struct StepInspectionSummary {
        var requiredPluginIDs: [String]
        var declaredCapabilities: [String]
        var usesClipboardExpression: Bool
        var usesOnDeviceAI: Bool
        var usesExternalExtension: Bool
        var stepCount: Int
    }

    private static func inspectSteps(
        _ steps: [WorkflowStep],
        pluginCapabilitiesByID: [String: [PluginCapability]]
    ) -> StepInspectionSummary {
        var plugins: Set<String> = []
        var capabilities: Set<String> = []
        var usesClipboard = false
        var usesAI = false
        var usesExternal = false
        var count = 0

        func walk(_ list: [WorkflowStep]) {
            for step in list {
                count += 1
                if step.kind.referencesClipboardExpression {
                    usesClipboard = true
                    capabilities.insert(PluginCapability.pasteboardObserve.rawValue)
                }
                switch step.kind {
                case .ocrExtract, .captureSmartRedact:
                    capabilities.insert(PluginCapability.localVision.rawValue)
                case .translateText(_, _, _, let engineID):
                    capabilities.insert(PluginCapability.localTranslation.rawValue)
                    if engineID?.requiresNetwork == true {
                        capabilities.insert(PluginCapability.networkOutbound.rawValue)
                    }
                case .onDeviceAI:
                    usesAI = true
                    capabilities.insert("onDeviceAI")
                case .deliverOutput(let copyText, let saveToDesk, _):
                    if copyText { capabilities.insert(PluginCapability.pasteboardWrite.rawValue) }
                    if saveToDesk { capabilities.insert(PluginCapability.assetStoreReadWrite.rawValue) }
                case .pluginStep(let pluginID, _, _, _) where !pluginID.isEmpty:
                    plugins.insert(pluginID)
                    for cap in pluginCapabilitiesByID[pluginID] ?? [] {
                        capabilities.insert(cap.rawValue)
                    }
                case .conditionalBranch(_, let thenSteps, let elseSteps, _):
                    walk(thenSteps)
                    walk(elseSteps)
                case .splitTee(let primarySteps, let secondarySteps):
                    walk(primarySteps)
                    walk(secondarySteps)
                default:
                    if step.kind.isExternalToolStep {
                        usesExternal = true
                        capabilities.insert("externalTool")
                    }
                }
            }
        }

        walk(steps)
        return StepInspectionSummary(
            requiredPluginIDs: plugins.sorted(),
            declaredCapabilities: capabilities.sorted(),
            usesClipboardExpression: usesClipboard,
            usesOnDeviceAI: usesAI,
            usesExternalExtension: usesExternal,
            stepCount: count
        )
    }

    public func encodedJSON() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }

    /// Inspects and sanitizes a `.weaveflow` payload into a Permission Diff Review Card (`FLOW-P3-03`)
    /// by independently scanning the decoded AST rather than trusting untrusted header flags.
    public static func reviewForImport(
        from data: Data,
        activePluginIDs: Set<String> = [],
        disabledPluginIDs: Set<String> = [],
        pluginCapabilitiesByID: [String: [PluginCapability]] = [:]
    ) throws -> WeaveFlowImportReview {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let doc = try decoder.decode(WeaveFlowExportDocument.self, from: data)
        var imported = doc.workflow
        let cleanName = imported.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let sanitization = sanitizeSteps(imported.steps, assignFreshIDs: true)
        let inspection = inspectSteps(sanitization.steps, pluginCapabilitiesByID: pluginCapabilitiesByID)

        if imported.inputSourceMode == .latestClipboard {
            // Re-declare pasteboardObserve when workflow pulls latest clipboard.
        }

        var capabilitySet = Set(inspection.declaredCapabilities)
        capabilitySet.formUnion(doc.declaredCapabilities)
        if imported.inputSourceMode == .latestClipboard {
            capabilitySet.insert(PluginCapability.pasteboardObserve.rawValue)
        }

        imported = SerialWorkflowDefinition(
            id: UUID(),
            name: cleanName.isEmpty ? "Imported Flow" : String(cleanName.prefix(80)),
            steps: sanitization.steps.isEmpty ? [WorkflowStepTemplate.deliverOutput.makeDefaultStep()] : sanitization.steps,
            failurePolicy: imported.failurePolicy,
            updatedAt: Date(),
            isPinned: false,
            isPinnedToIslandDrop: false,
            iconName: imported.iconName,
            inputSourceMode: imported.inputSourceMode,
            itemErrorPolicy: imported.itemErrorPolicy,
            recipeID: nil,
            workspaceProfileIDs: []
        )

        let knownPluginPoolProvided = !activePluginIDs.isEmpty || !disabledPluginIDs.isEmpty
        let disabled: [String] = knownPluginPoolProvided
            ? inspection.requiredPluginIDs.filter { disabledPluginIDs.contains($0) && !activePluginIDs.contains($0) }
            : []
        let missing: [String] = knownPluginPoolProvided
            ? inspection.requiredPluginIDs.filter { !activePluginIDs.contains($0) && !disabledPluginIDs.contains($0) }
            : []

        let riskLevel: FlowImportRiskLevel
        if inspection.usesExternalExtension || capabilitySet.contains(PluginCapability.networkOutbound.rawValue) {
            riskLevel = .high
        } else if inspection.usesClipboardExpression
            || inspection.usesOnDeviceAI
            || sanitization.strippedExportPathCount > 0
            || !missing.isEmpty
            || !disabled.isEmpty
            || imported.inputSourceMode == .latestClipboard {
            riskLevel = .elevated
        } else {
            riskLevel = .standard
        }

        return WeaveFlowImportReview(
            sourceSchemaVersion: doc.schemaVersion,
            exportedAt: doc.exportedAt,
            sanitizedWorkflow: imported,
            requiredPluginIDs: inspection.requiredPluginIDs,
            missingPluginIDs: missing,
            disabledPluginIDs: disabled,
            declaredCapabilities: capabilitySet.sorted(),
            usesClipboardExpression: inspection.usesClipboardExpression,
            usesOnDeviceAI: inspection.usesOnDeviceAI,
            usesExternalExtension: inspection.usesExternalExtension,
            strippedExportPathCount: sanitization.strippedExportPathCount,
            clearedExternalCommandCount: sanitization.clearedExternalCommandCount,
            stepCount: inspection.stepCount,
            riskLevel: riskLevel
        )
    }

    /// Decodes a `.weaveflow` payload and strips any untrusted filesystem export paths, assigning fresh IDs.
    public static func decodeSanitized(from data: Data) throws -> (workflow: SerialWorkflowDefinition, requiredPluginIDs: [String]) {
        let review = try reviewForImport(from: data)
        return (review.sanitizedWorkflow, review.requiredPluginIDs)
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
    case invalidRegexPattern(stepID: UUID, stepIndex: Int)
    case nestedControlFlowNotSupported(stepID: UUID, stepIndex: Int)
    case externalToolCommandRequired(stepID: UUID, stepIndex: Int)
    case externalExtensionDisabled(stepID: UUID, stepIndex: Int)
    case invalidTranslationLanguages(stepID: UUID, stepIndex: Int)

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
        case .invalidRegexPattern(let id, _): "invalidRegexPattern-\(id.uuidString)"
        case .nestedControlFlowNotSupported(let id, _): "nestedControlFlowNotSupported-\(id.uuidString)"
        case .externalToolCommandRequired(let id, _): "externalToolCommandRequired-\(id.uuidString)"
        case .externalExtensionDisabled(let id, _): "externalExtensionDisabled-\(id.uuidString)"
        case .invalidTranslationLanguages(let id, _): "invalidTranslationLanguages-\(id.uuidString)"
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
        case .invalidRegexPattern: "flow.validation.invalidRegex"
        case .nestedControlFlowNotSupported: "flow.validation.nestedControlFlow"
        case .externalToolCommandRequired: "flow.validation.externalCommandRequired"
        case .externalExtensionDisabled: "flow.validation.externalDisabled"
        case .invalidTranslationLanguages: "flow.validation.invalidTranslationLanguages"
        }
    }
}

public enum WorkflowValidator {
    public static func validate(
        _ workflow: SerialWorkflowDefinition,
        pluginSteps: [RegisteredPluginFlowStep] = [],
        externalExtensionPolicy: FlowExternalExtensionPolicy = .disabledDefault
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

        _ = validateChain(
            enabledSteps,
            initialKinds: Set(AssetKind.allCases),
            depth: 0,
            pluginSteps: pluginSteps,
            externalExtensionPolicy: externalExtensionPolicy,
            issues: &issues
        )

        return issues
    }

    @discardableResult
    private static func validateChain(
        _ steps: [WorkflowStep],
        initialKinds: Set<AssetKind>,
        depth: Int,
        pluginSteps: [RegisteredPluginFlowStep],
        externalExtensionPolicy: FlowExternalExtensionPolicy,
        issues: inout [WorkflowValidationIssue]
    ) -> Set<AssetKind> {
        var currentKinds = initialKinds

        for (index, step) in steps.enumerated() where step.isEnabled {
            if !(1.0...300.0).contains(step.timeoutSeconds) || step.timeoutSeconds.isNaN {
                issues.append(.invalidTimeout(stepID: step.id, stepIndex: index))
            }

            if depth > 0 && step.kind.isControlFlow {
                issues.append(.nestedControlFlowNotSupported(stepID: step.id, stepIndex: index))
                continue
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
            case .conditionalBranch(let condition, let thenSteps, let elseSteps, let elsePassthrough):
                validateCondition(condition, stepID: step.id, stepIndex: index, issues: &issues)
                let thenEnabled = thenSteps.filter(\.isEnabled)
                let elseEnabled = elseSteps.filter(\.isEnabled)
                if thenEnabled.isEmpty && elseEnabled.isEmpty && !elsePassthrough {
                    issues.append(.noEnabledSteps)
                }
                let thenIn: Set<AssetKind> = if case .assetKindIs(let kind) = condition { [kind] } else { currentKinds }
                let elseIn: Set<AssetKind> = {
                    if case .assetKindIs(let kind) = condition {
                        let rem = currentKinds.subtracting([kind])
                        return rem.isEmpty ? currentKinds : rem
                    }
                    return currentKinds
                }()
                _ = validateChain(thenEnabled, initialKinds: thenIn, depth: depth + 1, pluginSteps: pluginSteps, externalExtensionPolicy: externalExtensionPolicy, issues: &issues)
                _ = validateChain(elseEnabled, initialKinds: elseIn, depth: depth + 1, pluginSteps: pluginSteps, externalExtensionPolicy: externalExtensionPolicy, issues: &issues)
            case .splitTee(let primarySteps, let secondarySteps):
                let pEnabled = primarySteps.filter(\.isEnabled)
                let sEnabled = secondarySteps.filter(\.isEnabled)
                if pEnabled.isEmpty && sEnabled.isEmpty {
                    issues.append(.noEnabledSteps)
                }
                _ = validateChain(pEnabled, initialKinds: currentKinds, depth: depth + 1, pluginSteps: pluginSteps, externalExtensionPolicy: externalExtensionPolicy, issues: &issues)
                _ = validateChain(sEnabled, initialKinds: currentKinds, depth: depth + 1, pluginSteps: pluginSteps, externalExtensionPolicy: externalExtensionPolicy, issues: &issues)
            case .ocrExtract(let languages, _):
                if languages.isEmpty {
                    issues.append(.emptyOCRLanguages(stepID: step.id, stepIndex: index))
                }
            case .cleanText, .onDeviceAI:
                break
            case .translateText(let sourceLanguage, let targetLanguage, _, _):
                let src = OfflineTranslationFormatter.normalizedCode(sourceLanguage)
                let dst = OfflineTranslationFormatter.normalizedCode(targetLanguage)
                if let src, let dst, src == dst {
                    issues.append(.invalidTranslationLanguages(stepID: step.id, stepIndex: index))
                }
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
            case .externalTool(let commandID, _, _):
                if !externalExtensionPolicy.isEnabled {
                    issues.append(.externalExtensionDisabled(stepID: step.id, stepIndex: index))
                } else if externalExtensionPolicy.command(id: commandID) == nil {
                    issues.append(.externalToolCommandRequired(stepID: step.id, stepIndex: index))
                }
            }

            currentKinds = step.kind.outputKinds(given: currentKinds, pluginSteps: pluginSteps)
        }

        return currentKinds
    }

    private static func validateCondition(
        _ condition: WorkflowCondition,
        stepID: UUID,
        stepIndex: Int,
        issues: inout [WorkflowValidationIssue]
    ) {
        switch condition {
        case .byteSizeAtLeastKB(let kb), .byteSizeAtMostKB(let kb):
            if kb < 0 {
                issues.append(.invalidImageParameters(stepID: stepID, stepIndex: stepIndex))
            }
        case .imageWidthAtLeast(let px), .imageHeightAtLeast(let px):
            if !(1...65_536).contains(px) {
                issues.append(.invalidImageParameters(stepID: stepID, stepIndex: stepIndex))
            }
        case .itemCountAtLeast(let count):
            if count < 1 {
                issues.append(.invalidImageParameters(stepID: stepID, stepIndex: stepIndex))
            }
        case .filenameMatchesRegex(let pattern):
            let trimmed = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, trimmed.count <= 120 else {
                issues.append(.invalidRegexPattern(stepID: stepID, stepIndex: stepIndex))
                return
            }
            if !WorkflowExpressionEvaluator.containsExpressionSyntax(trimmed) {
                if (try? NSRegularExpression(pattern: trimmed)) == nil {
                    issues.append(.invalidRegexPattern(stepID: stepID, stepIndex: stepIndex))
                }
            }
        case .textContainsKeyword(let keyword, _):
            if keyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                issues.append(.invalidRegexPattern(stepID: stepID, stepIndex: stepIndex))
            }
        case .assetKindIs:
            break
        }
    }

    public static func isSafeSingleNameComponent(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 80 else { return false }
        let normalizedForSyntax = WorkflowExpressionEvaluator.replacingSafeDateExpressionsForValidation(trimmed)
        guard !normalizedForSyntax.contains("/"),
              !normalizedForSyntax.contains("\\"),
              !normalizedForSyntax.contains(":"),
              !normalizedForSyntax.contains(".."),
              !normalizedForSyntax.contains("\0") else {
            return false
        }
        return normalizedForSyntax != "." && normalizedForSyntax != ".."
    }

    public static func isSafeDirectoryPathSyntax(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("\0") else { return false }
        let components = (trimmed as NSString).pathComponents
        return !components.contains("..")
    }
}

public enum WorkflowFilenameFormatter {
    public static var availableTokens: [String] {
        WorkflowExpressionEvaluator.availableTokens
    }

    public static func format(
        template: String,
        originalStem: String,
        fileExtension: String,
        sourceApp: String? = nil,
        date: Date = Date(),
        oneBasedIndex: Int,
        stepOutputs: [Int: WorkflowStepOutputSnapshot] = [:],
        clipboardText: String? = nil
    ) -> String {
        let indexToken = String(format: "%02d", max(1, oneBasedIndex))
        let ctx = WorkflowExpressionContext(
            stepOutputs: stepOutputs,
            sourceApp: sourceApp,
            clipboardText: clipboardText,
            date: date,
            itemIndex: oneBasedIndex,
            originalStem: originalStem,
            fileExtension: fileExtension
        )
        return WorkflowExpressionEvaluator.evaluate(
            template,
            context: ctx,
            sanitizeForFilename: true,
            filenameFallback: "weave_\(indexToken)"
        )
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
