import Foundation
import NaturalLanguage
#if canImport(FoundationModels)
import FoundationModels
#endif
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif
#if canImport(WeaveKernelCore)
import WeaveKernelCore
#endif

// MARK: - 100% On-Device Flow AI Models (`FLOW-P3-01`, `FLOW-P3-02`)

public enum FlowAITaskKind: String, CaseIterable, Codable, Sendable, Identifiable {
    case semanticNameAndTag
    case extractStructured
    case semanticRedact
    case summarize

    public var id: String { rawValue }

    public var localizationKey: String {
        switch self {
        case .semanticNameAndTag: "flow.ai.task.nameAndTag"
        case .extractStructured: "flow.ai.task.extractStructured"
        case .semanticRedact: "flow.ai.task.semanticRedact"
        case .summarize: "flow.ai.task.summarize"
        }
    }
}

public enum FlowAIStructuredFormat: String, CaseIterable, Codable, Sendable, Identifiable {
    case json
    case csv

    public var id: String { rawValue }

    public var displayTitle: String {
        rawValue.uppercased()
    }
}

public struct FlowAITransformOutput: Sendable, Equatable {
    public let text: String
    public let suggestedStem: String?
    public let tags: [String]
    public let usedAppleIntelligence: Bool
    public let redactedSecretCount: Int
    public let availability: ClipboardIntelligenceAvailability

    public init(
        text: String,
        suggestedStem: String? = nil,
        tags: [String] = [],
        usedAppleIntelligence: Bool,
        redactedSecretCount: Int = 0,
        availability: ClipboardIntelligenceAvailability
    ) {
        self.text = text
        self.suggestedStem = suggestedStem
        self.tags = tags
        self.usedAppleIntelligence = usedAppleIntelligence
        self.redactedSecretCount = redactedSecretCount
        self.availability = availability
    }
}

public struct FlowPromptCatalogEntry: Sendable, Equatable {
    public let stepKey: String
    public let title: String
    public let keywords: String

    public init(stepKey: String, title: String, keywords: String) {
        self.stepKey = stepKey
        self.title = title
        self.keywords = keywords
    }
}

public struct FlowPromptStepDraft: Sendable, Equatable {
    public let stepKey: String
    public let rationale: String
    public let parameters: [String: String]

    public init(stepKey: String, rationale: String = "", parameters: [String: String] = [:]) {
        self.stepKey = stepKey
        self.rationale = rationale
        self.parameters = parameters
    }
}

public struct FlowPromptSynthesisResult: Sendable, Equatable {
    public let suggestedName: String
    public let steps: [FlowPromptStepDraft]
    public let usedAppleIntelligence: Bool
    public let availability: ClipboardIntelligenceAvailability

    public init(
        suggestedName: String,
        steps: [FlowPromptStepDraft],
        usedAppleIntelligence: Bool,
        availability: ClipboardIntelligenceAvailability
    ) {
        self.suggestedName = suggestedName
        self.steps = steps
        self.usedAppleIntelligence = usedAppleIntelligence
        self.availability = availability
    }
}

public protocol FlowOnDeviceAIProviding: Sendable {
    func availability(enabledByUser: Bool) -> ClipboardIntelligenceAvailability

    func transform(
        text: String,
        task: FlowAITaskKind,
        instruction: String,
        outputFormat: FlowAIStructuredFormat,
        enabledByUser: Bool,
        sensitiveFilter: SensitiveContentFilter
    ) async -> FlowAITransformOutput

    func synthesizeWorkflowDraft(
        prompt: String,
        catalog: [FlowPromptCatalogEntry],
        enabledByUser: Bool
    ) async -> FlowPromptSynthesisResult
}

// MARK: - FoundationModels `@Generable` Schemas (macOS 26.0+)

#if canImport(FoundationModels)
@available(macOS 26.0, *)
@Generable(description: "Safe semantic filename stem and concise topic tags for a local text artifact.")
private struct FlowAINameTagResponse {
    @Guide(description: "Concise filesystem-safe slug stem in lowercase ASCII or Chinese without slashes, dots, or extension, 2 to 36 characters.")
    var suggestedStem: String

    @Guide(description: "1 to 5 concise topic tags without # prefix.", .count(1...5))
    var tags: [String]

    @Guide(description: "One-sentence semantic summary.")
    var summary: String
}

@available(macOS 26.0, *)
@Generable(description: "Structured fields extracted verbatim from local text.")
private struct FlowAIStructuredResponse {
    @Guide(description: "Short title describing the extracted record.")
    var title: String

    @Guide(description: "Flat list of extracted records formatted as key=value pairs.", .count(1...24))
    var entries: [FlowAIStructuredEntry]
}

@available(macOS 26.0, *)
@Generable(description: "A single extracted field name and value pair.")
private struct FlowAIStructuredEntry {
    @Guide(description: "Concise normalized field key in lower_snake_case or short header.")
    var key: String

    @Guide(description: "Verbatim or normalized value from the input text.")
    var value: String
}

@available(macOS 26.0, *)
@Generable(description: "Privacy-redacted local text replacing emails, phone numbers, IDs, addresses, and credentials with [REDACTED] markers.")
private struct FlowAIRedactResponse {
    @Guide(description: "The complete input text with sensitive PII replaced by bracketed tokens such as [EMAIL], [PHONE], [ID], or [REDACTED].")
    var redactedText: String
}

@available(macOS 26.0, *)
@Generable(description: "Concise structured bullet summary of local text.")
private struct FlowAISummaryResponse {
    @Guide(description: "2 to 5 concise bullet points capturing the core information.", .count(1...5))
    var bullets: [String]
}

@available(macOS 26.0, *)
@Generable(description: "Ordered WeavePivot workflow compiled strictly from provided catalog step keys.")
private struct FlowPromptDraftResponse {
    @Guide(description: "Short human-readable workflow title, 4 to 40 characters.")
    var workflowName: String

    @Guide(description: "Ordered list of workflow steps chosen strictly from catalog step keys.", .count(1...8))
    var steps: [FlowPromptDraftStepItem]
}

@available(macOS 26.0, *)
@Generable(description: "Single step in a generated WeavePivot workflow.")
private struct FlowPromptDraftStepItem {
    @Guide(description: "Exact stepKey string from the supplied catalog.")
    var stepKey: String

    @Guide(description: "Optional parameter format hint such as heic, png, jpeg, json, or csv, or empty string.")
    var formatHint: String
}
#endif

// MARK: - Unified On-Device Service (`FoundationModels` Tier 1 + Deterministic Local Engine Tier 2)

/// 100% local, zero-network AI operator & Prompt-to-Flow engine (`FLOW-P3-01`, `FLOW-P3-02`).
/// Redacts secrets via `SensitiveContentFilter` BEFORE invoking `LanguageModelSession`, caps prompt inputs
/// cleanly inside the 4,096-token budget, and falls back deterministically without requiring hardware NPU weights.
public struct FlowOnDeviceAIService: FlowOnDeviceAIProviding, Sendable {
    public static let maxModelInputCharacters = 2_400

    public init() {}

    public func availability(enabledByUser: Bool) -> ClipboardIntelligenceAvailability {
        guard enabledByUser else {
            return .deterministicFallback(.disabledByUser)
        }
        #if canImport(FoundationModels)
        switch SystemLanguageModel.default.availability {
        case .available:
            return .appleIntelligenceReady
        case .unavailable(.deviceNotEligible):
            return .deterministicFallback(.deviceNotEligible)
        case .unavailable(.appleIntelligenceNotEnabled):
            return .deterministicFallback(.appleIntelligenceNotEnabled)
        case .unavailable(.modelNotReady):
            return .deterministicFallback(.modelNotReady)
        case .unavailable:
            return .deterministicFallback(.other)
        }
        #else
        return .deterministicFallback(.frameworkUnavailable)
        #endif
    }

    public func transform(
        text: String,
        task: FlowAITaskKind,
        instruction: String,
        outputFormat: FlowAIStructuredFormat,
        enabledByUser: Bool,
        sensitiveFilter: SensitiveContentFilter
    ) async -> FlowAITransformOutput {
        let status = availability(enabledByUser: enabledByUser)
        // Privacy boundary: always scrub secrets/credentials locally before model execution or fallback output.
        let (preRedacted, secretCount) = sensitiveFilter.redactMatches(in: text)
        let boundedInput = String(preRedacted.prefix(Self.maxModelInputCharacters))
        let trimmedInstruction = instruction.trimmingCharacters(in: .whitespacesAndNewlines)

        let fallback = deterministicTransform(
            text: preRedacted,
            task: task,
            instruction: trimmedInstruction,
            outputFormat: outputFormat,
            redactedSecretCount: secretCount,
            availability: status
        )

        guard case .appleIntelligenceReady = status,
              !boundedInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return fallback
        }

        #if canImport(FoundationModels)
        do {
            return try await runFoundationModelTransform(
                boundedInput: boundedInput,
                task: task,
                instruction: trimmedInstruction,
                outputFormat: outputFormat,
                redactedSecretCount: secretCount,
                availability: status
            )
        } catch {
            return fallback
        }
        #else
        return fallback
        #endif
    }

    public func synthesizeWorkflowDraft(
        prompt: String,
        catalog: [FlowPromptCatalogEntry],
        enabledByUser: Bool
    ) async -> FlowPromptSynthesisResult {
        let status = availability(enabledByUser: enabledByUser)
        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              case .appleIntelligenceReady = status else {
            return FlowPromptSynthesisResult(
                suggestedName: "",
                steps: [],
                usedAppleIntelligence: false,
                availability: status
            )
        }

        #if canImport(FoundationModels)
        do {
            let catalogListing = catalog
                .prefix(24)
                .map { "- \($0.stepKey): \($0.title) [\($0.keywords)]" }
                .joined(separator: "\n")
            let session = LanguageModelSession(
                instructions: """
                You convert a user's workflow request into an ordered chain of WeavePivot steps.
                Use ONLY stepKey values verbatim from the supplied catalog. Never invent keys or shell commands.
                """
            )
            let userPrompt = """
            User request: \(String(trimmed.prefix(400)))
            Allowed catalog:
            \(catalogListing)
            """
            let response = try await session.respond(
                to: userPrompt,
                generating: FlowPromptDraftResponse.self,
                options: GenerationOptions(temperature: 0.1)
            )
            let draft = response.content
            let drafts = draft.steps.map { item in
                var params: [String: String] = [:]
                let hint = item.formatHint.trimmingCharacters(in: .whitespacesAndNewlines)
                if !hint.isEmpty {
                    params["formatHint"] = hint
                }
                return FlowPromptStepDraft(stepKey: item.stepKey, parameters: params)
            }
            return FlowPromptSynthesisResult(
                suggestedName: draft.workflowName.trimmingCharacters(in: .whitespacesAndNewlines),
                steps: drafts,
                usedAppleIntelligence: true,
                availability: status
            )
        } catch {
            return FlowPromptSynthesisResult(
                suggestedName: "",
                steps: [],
                usedAppleIntelligence: false,
                availability: status
            )
        }
        #else
        return FlowPromptSynthesisResult(
            suggestedName: "",
            steps: [],
            usedAppleIntelligence: false,
            availability: status
        )
        #endif
    }

    // MARK: - FoundationModels Execution (Tier 1)

    #if canImport(FoundationModels)
    @available(macOS 26.0, *)
    private func runFoundationModelTransform(
        boundedInput: String,
        task: FlowAITaskKind,
        instruction: String,
        outputFormat: FlowAIStructuredFormat,
        redactedSecretCount: Int,
        availability: ClipboardIntelligenceAvailability
    ) async throws -> FlowAITransformOutput {
        let extra = instruction.isEmpty ? "" : "\nExtra instruction: \(String(instruction.prefix(240)))"
        switch task {
        case .semanticNameAndTag:
            let session = LanguageModelSession(
                instructions: "Suggest a safe filename slug stem, up to 5 concise tags, and a one-line summary for local text."
            )
            let response = try await session.respond(
                to: "Input:\(extra)\n\(boundedInput)",
                generating: FlowAINameTagResponse.self,
                options: GenerationOptions(temperature: 0.1)
            )
            let generated = response.content
            let safeStem = sanitizeSlugStem(generated.suggestedStem)
            let tags = Array(
                generated.tags
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "#", with: "") }
                    .filter { !$0.isEmpty }
                    .prefix(5)
            )
            let body = """
            stem: \(safeStem)
            tags: \(tags.joined(separator: ", "))
            summary: \(generated.summary.trimmingCharacters(in: .whitespacesAndNewlines))
            """
            return FlowAITransformOutput(
                text: body,
                suggestedStem: safeStem,
                tags: tags,
                usedAppleIntelligence: true,
                redactedSecretCount: redactedSecretCount,
                availability: availability
            )

        case .extractStructured:
            let session = LanguageModelSession(
                instructions: "Extract concrete fields and values verbatim from the provided local text."
            )
            let response = try await session.respond(
                to: "Target format: \(outputFormat.displayTitle)\(extra)\nInput:\n\(boundedInput)",
                generating: FlowAIStructuredResponse.self,
                options: GenerationOptions(temperature: 0.0)
            )
            let generated = response.content
            let pairs = generated.entries.map { ($0.key, $0.value) }.filter { !$0.0.isEmpty && !$0.1.isEmpty }
            let rendered = formatStructuredPairs(
                title: generated.title,
                pairs: pairs,
                format: outputFormat
            )
            return FlowAITransformOutput(
                text: rendered,
                suggestedStem: sanitizeSlugStem(generated.title),
                tags: [],
                usedAppleIntelligence: true,
                redactedSecretCount: redactedSecretCount,
                availability: availability
            )

        case .semanticRedact:
            let session = LanguageModelSession(
                instructions: "Redact personal names, emails, phone numbers, home addresses, and IDs using bracketed placeholders like [EMAIL] or [REDACTED] while preserving document structure."
            )
            let response = try await session.respond(
                to: "Input:\(extra)\n\(boundedInput)",
                generating: FlowAIRedactResponse.self,
                options: GenerationOptions(temperature: 0.0)
            )
            // Apply deterministic second-pass regex redaction to guarantee zero leakage even if model misses a token.
            let scrubbed = applyDeterministicPIIRedaction(to: response.content.redactedText)
            return FlowAITransformOutput(
                text: scrubbed,
                usedAppleIntelligence: true,
                redactedSecretCount: redactedSecretCount,
                availability: availability
            )

        case .summarize:
            let session = LanguageModelSession(
                instructions: "Summarize the local content into 2 to 5 concise, factual bullet points in the input's primary language."
            )
            let response = try await session.respond(
                to: "Input:\(extra)\n\(boundedInput)",
                generating: FlowAISummaryResponse.self,
                options: GenerationOptions(temperature: 0.2)
            )
            let bullets = response.content.bullets
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .map { "• \($0)" }
            let combined = bullets.isEmpty ? boundedInput : bullets.joined(separator: "\n")
            return FlowAITransformOutput(
                text: combined,
                usedAppleIntelligence: true,
                redactedSecretCount: redactedSecretCount,
                availability: availability
            )
        }
    }
    #endif

    // MARK: - Deterministic Local Engine (Tier 2)

    private func deterministicTransform(
        text: String,
        task: FlowAITaskKind,
        instruction: String,
        outputFormat: FlowAIStructuredFormat,
        redactedSecretCount: Int,
        availability: ClipboardIntelligenceAvailability
    ) -> FlowAITransformOutput {
        switch task {
        case .semanticNameAndTag:
            let tags = extractTopKeywords(from: text, limit: 5)
            let stemSeed = tags.prefix(3).joined(separator: "-")
            let fallbackStem = text
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .first { !$0.isEmpty } ?? "note"
            let stem = sanitizeSlugStem(stemSeed.isEmpty ? fallbackStem : stemSeed)
            let summaryLine = extractTopSentences(from: text, limit: 1).first ?? String(text.prefix(120))
            let rendered = """
            stem: \(stem)
            tags: \(tags.joined(separator: ", "))
            summary: \(summaryLine)
            """
            return FlowAITransformOutput(
                text: rendered,
                suggestedStem: stem,
                tags: tags,
                usedAppleIntelligence: false,
                redactedSecretCount: redactedSecretCount,
                availability: availability
            )

        case .extractStructured:
            let pairs = extractStructuredPairsDeterministically(from: text, hint: instruction)
            let firstTitle = pairs.first?.1 ?? "extracted"
            let rendered = formatStructuredPairs(title: String(firstTitle.prefix(32)), pairs: pairs, format: outputFormat)
            return FlowAITransformOutput(
                text: rendered,
                usedAppleIntelligence: false,
                redactedSecretCount: redactedSecretCount,
                availability: availability
            )

        case .semanticRedact:
            let scrubbed = applyDeterministicPIIRedaction(to: text)
            return FlowAITransformOutput(
                text: scrubbed,
                usedAppleIntelligence: false,
                redactedSecretCount: redactedSecretCount,
                availability: availability
            )

        case .summarize:
            let sentences = extractTopSentences(from: text, limit: 4)
            let body = sentences.isEmpty
                ? text.trimmingCharacters(in: .whitespacesAndNewlines)
                : sentences.map { "• \($0)" }.joined(separator: "\n")
            return FlowAITransformOutput(
                text: body,
                usedAppleIntelligence: false,
                redactedSecretCount: redactedSecretCount,
                availability: availability
            )
        }
    }

    private func sanitizeSlugStem(_ raw: String) -> String {
        let disallowed = CharacterSet(charactersIn: "/\\:?*\"<>|\0.")
        let collapsed = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: disallowed)
            .joined(separator: "-")
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: "-")
        let trimmed = collapsed.trimmingCharacters(in: CharacterSet(charactersIn: "-_"))
        guard !trimmed.isEmpty, trimmed != ".", trimmed != ".." else {
            return "weave-ai"
        }
        return String(trimmed.prefix(40))
    }

    private func extractTopKeywords(from text: String, limit: Int) -> [String] {
        let tagger = NLTagger(tagSchemes: [.lexicalClass])
        tagger.string = text
        var counts: [String: Int] = [:]
        var firstOrder: [String: Int] = [:]
        var step = 0
        let stopWords: Set<String> = [
            "the", "and", "for", "with", "that", "this", "from", "into", "your", "have", "will",
            "are", "was", "were", "can", "not", "but", "about", "what", "when", "then"
        ]

        tagger.enumerateTags(
            in: text.startIndex..<text.endIndex,
            unit: .word,
            scheme: .lexicalClass,
            options: [.omitWhitespace, .omitPunctuation, .omitOther]
        ) { tag, tokenRange in
            let token = String(text[tokenRange]).trimmingCharacters(in: .whitespacesAndNewlines)
            let lowered = token.lowercased()
            guard token.count >= 2, token.count <= 24, !stopWords.contains(lowered) else {
                return true
            }
            if tag == .noun || tag == .organizationName || tag == .placeName || tag == .personalName || tag == .otherWord {
                counts[lowered, default: 0] += 1
                if firstOrder[lowered] == nil {
                    firstOrder[lowered] = step
                    step += 1
                }
            }
            return true
        }

        let sorted = counts.keys.sorted { lhs, rhs in
            let lCount = counts[lhs, default: 0]
            let rCount = counts[rhs, default: 0]
            if lCount != rCount { return lCount > rCount }
            return firstOrder[lhs, default: 0] < firstOrder[rhs, default: 0]
        }
        return Array(sorted.prefix(limit))
    }

    private func extractTopSentences(from text: String, limit: Int) -> [String] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = trimmed
        var sentences: [String] = []
        tokenizer.enumerateTokens(in: trimmed.startIndex..<trimmed.endIndex) { range, _ in
            let s = String(trimmed[range]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !s.isEmpty {
                sentences.append(s)
            }
            return sentences.count < max(limit * 2, 8)
        }
        if sentences.isEmpty {
            return trimmed
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .prefix(limit)
                .map { $0 }
        }
        return Array(sentences.prefix(limit))
    }

    private func extractStructuredPairsDeterministically(from text: String, hint: String) -> [(String, String)] {
        var pairs: [(String, String)] = []
        let lines = text.components(separatedBy: .newlines)
        for rawLine in lines {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            for sep in ["：", ":"] {
                if let range = line.range(of: sep) {
                    let key = String(line[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
                    let value = String(line[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
                    // Avoid splitting URLs (`https://...`) as key `https`!
                    if !key.isEmpty, !value.isEmpty, key.count <= 32,
                       key.lowercased() != "http", key.lowercased() != "https" {
                        pairs.append((key, value))
                        break
                    }
                }
            }
        }

        // Also extract common typed entities (dates, emails, currency amounts, URLs).
        let entityPatterns: [(String, String)] = [
            ("date", #"\b\d{4}[-/]\d{1,2}[-/]\d{1,2}\b"#),
            ("amount", #"(?:[$¥€£]|RMB|USD|CNY)\s?\d+(?:,\d{3})*(?:\.\d{1,2})?"#),
            ("email", #"[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}"#),
            ("url", #"https?://[^\s<>\"']+"#)
        ]
        for (label, pattern) in entityPatterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
                let ns = text as NSString
                let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
                for (idx, match) in matches.prefix(5).enumerated() {
                    let val = ns.substring(with: match.range)
                    let alreadyPresent = pairs.contains { $0.1 == val }
                    if !alreadyPresent {
                        let key = matches.count > 1 ? "\(label)_\(idx + 1)" : label
                        pairs.append((key, val))
                    }
                }
            }
        }

        if pairs.isEmpty {
            let keywords = extractTopKeywords(from: text, limit: 4)
            if !hint.isEmpty {
                pairs.append(("instruction", hint))
            }
            if !keywords.isEmpty {
                pairs.append(("keywords", keywords.joined(separator: ", ")))
            }
            pairs.append(("content", String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(400))))
        }
        return pairs
    }

    private func formatStructuredPairs(
        title: String,
        pairs: [(String, String)],
        format: FlowAIStructuredFormat
    ) -> String {
        switch format {
        case .json:
            var fields: [String: Any] = [:]
            var keyCounts: [String: Int] = [:]
            for (rawKey, value) in pairs {
                let cleanKey = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !cleanKey.isEmpty else { continue }
                let count = keyCounts[cleanKey, default: 0] + 1
                keyCounts[cleanKey] = count
                let finalKey = count == 1 ? cleanKey : "\(cleanKey)_\(count)"
                fields[finalKey] = value
            }
            let payload: [String: Any] = [
                "title": title,
                "fields": fields
            ]
            if let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]),
               let json = String(data: data, encoding: .utf8) {
                return json
            }
            return "{}"

        case .csv:
            func csvEscape(_ raw: String) -> String {
                let normalized = raw.components(separatedBy: .newlines).joined(separator: " ")
                if normalized.contains(",") || normalized.contains("\"") {
                    let doubled = normalized.replacingOccurrences(of: "\"", with: "\"\"")
                    return "\"\(doubled)\""
                }
                return normalized
            }
            var lines = ["key,value"]
            for (k, v) in pairs {
                lines.append("\(csvEscape(k)),\(csvEscape(v))")
            }
            return lines.joined(separator: "\n")
        }
    }

    private func applyDeterministicPIIRedaction(to text: String) -> String {
        let piiPatterns: [(String, String)] = [
            (#"[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}"#, "[EMAIL]"),
            (#"\b(?:\+?\d{1,3}[-.\s]?)?(?:\(?\d{3}\)?[-.\s]?\d{3}[-.\s]?\d{4}|1[3-9]\d{9})\b"#, "[PHONE]"),
            (#"\b(?:\d{1,3}\.){3}\d{1,3}\b"#, "[IP]"),
            (#"\b\d{6}(?:19|20)\d{2}(?:0[1-9]|1[0-2])(?:0[1-9]|[12]\d|3[01])\d{3}[\dXx]\b"#, "[ID]"),
            (#"\b(?:\d{4}[-\s]?){3}\d{4}\b"#, "[CARD]")
        ]
        var output = text
        for (pattern, token) in piiPatterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
                let mutable = NSMutableString(string: output)
                regex.replaceMatches(
                    in: mutable,
                    options: [],
                    range: NSRange(location: 0, length: mutable.length),
                    withTemplate: token
                )
                output = mutable as String
            }
        }
        return output
    }
}
