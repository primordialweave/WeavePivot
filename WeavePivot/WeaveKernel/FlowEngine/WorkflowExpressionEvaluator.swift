import Foundation
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif
#if canImport(WeaveKernelCore)
import WeaveKernelCore
#endif

/// Snapshot of a completed step's outputs available to downstream cross-step expressions (`FLOW-P2-03`).
public struct WorkflowStepOutputSnapshot: Codable, Sendable, Equatable {
    public static let maxCapturedTextBytes = 64 * 1024

    public let stepNumber: Int
    public let stepID: UUID
    public let text: String?
    public let itemCount: Int
    public let primaryStem: String?

    public init(
        stepNumber: Int,
        stepID: UUID,
        text: String? = nil,
        itemCount: Int = 0,
        primaryStem: String? = nil
    ) {
        self.stepNumber = stepNumber
        self.stepID = stepID
        if let text, !text.isEmpty {
            let trimmed = text.utf8.count > Self.maxCapturedTextBytes
                ? String(text.prefix(16_384))
                : text
            self.text = trimmed
        } else {
            self.text = nil
        }
        self.itemCount = max(0, itemCount)
        self.primaryStem = primaryStem
    }
}

/// Immutable per-item expression context evaluated by `WorkflowExpressionEvaluator` (`FLOW-P2-03`).
/// Under Mist Shield (`ADR-006`), callers MUST pass `clipboardText: nil`.
public struct WorkflowExpressionContext: Sendable, Equatable {
    public var stepOutputs: [Int: WorkflowStepOutputSnapshot]
    public var sourceApp: String?
    public var clipboardText: String?
    public var date: Date
    public var timeZone: TimeZone
    public var itemIndex: Int
    public var originalStem: String
    public var fileExtension: String

    public init(
        stepOutputs: [Int: WorkflowStepOutputSnapshot] = [:],
        sourceApp: String? = nil,
        clipboardText: String? = nil,
        date: Date = Date(),
        timeZone: TimeZone = .current,
        itemIndex: Int = 1,
        originalStem: String = "item",
        fileExtension: String = ""
    ) {
        self.stepOutputs = stepOutputs
        self.sourceApp = sourceApp
        self.clipboardText = clipboardText
        self.date = date
        self.timeZone = timeZone
        self.itemIndex = max(1, itemIndex)
        self.originalStem = originalStem
        self.fileExtension = fileExtension
    }
}

/// Pure, zero-UI dynamic expression evaluator for Weave Flow (`FLOW-P2-03`).
/// Supports `{name}`, `{ext}`, `{index}`, `{sourceApp}`, `{date}`, `{date:yyyy-MM}`, `{time}`,
/// `{clipboard}` (redacted/empty under Mist Shield), and `{stepN.text}` / `{stepN.count}` / `{stepN.name}`.
public enum WorkflowExpressionEvaluator {
    public static let availableTokens: [String] = [
        "{name}",
        "{date}",
        "{date:yyyy-MM}",
        "{time}",
        "{index}",
        "{sourceApp}",
        "{step1.text}",
        "{step1.count}",
        "{clipboard}"
    ]

    private static let safeDateFormatCharacters = CharacterSet(
        charactersIn: "yYMdHhmSwE-_."
    )

    public static func containsExpressionSyntax(_ raw: String) -> Bool {
        raw.contains("{") && raw.contains("}")
    }

    public static func referencesClipboard(in raw: String) -> Bool {
        raw.contains("{clipboard}")
    }

    /// Evaluates dynamic tokens in `template` against `context`.
    /// When `sanitizeForFilename` is `true`, strips unsafe path separators/newlines and bounds output length.
    public static func evaluate(
        _ template: String,
        context: WorkflowExpressionContext,
        sanitizeForFilename: Bool = false,
        filenameFallback: String = "weave"
    ) -> String {
        guard !template.isEmpty else {
            return sanitizeForFilename ? filenameFallback : ""
        }
        guard containsExpressionSyntax(template) else {
            return sanitizeForFilename ? sanitizeFilenameComponent(template, fallback: filenameFallback) : template
        }

        var output = ""
        output.reserveCapacity(template.count + 24)
        var cursor = template.startIndex

        while cursor < template.endIndex {
            guard let openBrace = template[cursor...].firstIndex(of: "{") else {
                output.append(contentsOf: template[cursor...])
                break
            }
            output.append(contentsOf: template[cursor..<openBrace])

            let afterOpen = template.index(after: openBrace)
            guard afterOpen < template.endIndex,
                  let closeBrace = template[afterOpen...].firstIndex(of: "}") else {
                output.append(contentsOf: template[openBrace...])
                break
            }

            let rawToken = String(template[afterOpen..<closeBrace])
            if let resolved = resolveToken(rawToken, context: context, sanitizeForFilename: sanitizeForFilename) {
                output.append(resolved)
            } else {
                output.append("{")
                output.append(rawToken)
                output.append("}")
            }
            cursor = template.index(after: closeBrace)
        }

        if sanitizeForFilename {
            return sanitizeFilenameComponent(output, fallback: filenameFallback)
        }
        return output
    }

    /// Replaces valid `{date:<safe-format>}` tokens with a benign placeholder so filename validators
    /// can distinguish `{date:yyyy-MM}` from forbidden literal colons (`:`).
    public static func replacingSafeDateExpressionsForValidation(_ template: String) -> String {
        guard template.contains("{date:") else { return template }
        var output = ""
        var cursor = template.startIndex
        while cursor < template.endIndex {
            guard let openBrace = template[cursor...].firstIndex(of: "{") else {
                output.append(contentsOf: template[cursor...])
                break
            }
            output.append(contentsOf: template[cursor..<openBrace])
            let afterOpen = template.index(after: openBrace)
            guard afterOpen < template.endIndex,
                  let closeBrace = template[afterOpen...].firstIndex(of: "}") else {
                output.append(contentsOf: template[openBrace...])
                break
            }
            let rawToken = String(template[afterOpen..<closeBrace])
            if rawToken.hasPrefix("date:") {
                let fmt = String(rawToken.dropFirst("date:".count))
                if isSafeDateFormat(fmt) {
                    output.append("DATE")
                    cursor = template.index(after: closeBrace)
                    continue
                }
            }
            output.append("{")
            output.append(rawToken)
            output.append("}")
            cursor = template.index(after: closeBrace)
        }
        return output
    }

    public static func isSafeDateFormat(_ format: String) -> Bool {
        let trimmed = format.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, trimmed.count <= 24 else { return false }
        guard !trimmed.contains("..") else { return false }
        return trimmed.unicodeScalars.allSatisfy { safeDateFormatCharacters.contains($0) }
    }

    public static func sanitizeFilenameComponent(_ raw: String, fallback: String) -> String {
        let collapsedLines = raw
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        let cleaned = collapsedLines
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: "\\", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .replacingOccurrences(of: "..", with: "-")
            .replacingOccurrences(of: "\0", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, cleaned != ".", cleaned != ".." else {
            return fallback
        }
        return String(cleaned.prefix(80))
    }

    /// Resolves string-valued plugin step parameters containing expression syntax without touching non-string parameters.
    public static func resolvePluginParameters(
        _ parameters: [String: PluginSettingValue],
        context: WorkflowExpressionContext
    ) -> [String: PluginSettingValue] {
        var resolved = parameters
        for (key, value) in parameters {
            if case .string(let raw) = value, containsExpressionSyntax(raw) {
                resolved[key] = .string(evaluate(raw, context: context, sanitizeForFilename: false))
            }
        }
        return resolved
    }

    private static func resolveToken(
        _ rawToken: String,
        context: WorkflowExpressionContext,
        sanitizeForFilename: Bool
    ) -> String? {
        switch rawToken {
        case "name":
            return sanitizeForFilename
                ? sanitizeFilenameComponent(context.originalStem, fallback: "item")
                : context.originalStem

        case "ext":
            return ManagedBlobStore.sanitizeExtension(context.fileExtension)

        case "index":
            return String(format: "%02d", max(1, context.itemIndex))

        case "sourceApp":
            let app = context.sourceApp?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let effective = app.isEmpty ? "weave" : app
            return sanitizeForFilename
                ? sanitizeFilenameComponent(effective, fallback: "weave")
                : effective

        case "date":
            return formatDate(context.date, format: "yyyyMMdd", timeZone: context.timeZone)

        case "time":
            return formatDate(context.date, format: "HHmmss", timeZone: context.timeZone)

        case "clipboard":
            let text = context.clipboardText ?? ""
            if sanitizeForFilename {
                let firstLine = text.components(separatedBy: .newlines).first ?? ""
                return sanitizeFilenameComponent(String(firstLine.prefix(48)), fallback: "")
            }
            return text

        default:
            if rawToken.hasPrefix("date:") {
                let customFormat = String(rawToken.dropFirst("date:".count))
                guard isSafeDateFormat(customFormat) else { return nil }
                return formatDate(context.date, format: customFormat, timeZone: context.timeZone)
            }

            if rawToken.hasPrefix("step") {
                return resolveStepReference(
                    String(rawToken.dropFirst("step".count)),
                    context: context,
                    sanitizeForFilename: sanitizeForFilename
                )
            }

            return nil
        }
    }

    private static func resolveStepReference(
        _ suffix: String,
        context: WorkflowExpressionContext,
        sanitizeForFilename: Bool
    ) -> String? {
        let parts = suffix.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2, let stepNum = Int(parts[0]), stepNum >= 1 else {
            return nil
        }
        let field = String(parts[1])
        let snapshot = context.stepOutputs[stepNum]
        switch field {
        case "text":
            let raw = snapshot?.text ?? ""
            if sanitizeForFilename {
                let firstLine = raw
                    .components(separatedBy: .newlines)
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .first { !$0.isEmpty } ?? ""
                return sanitizeFilenameComponent(String(firstLine.prefix(48)), fallback: "")
            }
            return raw

        case "count":
            return String(snapshot?.itemCount ?? 0)

        case "name":
            let stem = snapshot?.primaryStem ?? ""
            return sanitizeForFilename ? sanitizeFilenameComponent(stem, fallback: "") : stem

        default:
            return nil
        }
    }

    private static func formatDate(_ date: Date, format: String, timeZone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = format
        return formatter.string(from: date)
    }
}
