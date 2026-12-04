import Foundation
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

/// Deterministic OCR text cleanup engine (`FLOW-01`):
/// merges single OCR line wraps (CJK & Latin hyphenation) while keeping paragraphs, lists, and code blocks intact.
public struct OCRTextCleaner: Sendable {
    public init() {}

    public static func clean(_ raw: String) -> String {
        clean(raw, mergeLineWraps: true, trimWhitespace: true, collapseBlankLines: true)
    }

    /// Configurable text cleanup used by both V0.2 presets (`FLOW-01`) and V0.3 serial workflows (`FLOW-02`).
    public static func clean(
        _ raw: String,
        mergeLineWraps: Bool,
        trimWhitespace: Bool,
        collapseBlankLines: Bool
    ) -> String {
        let normalized = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        if mergeLineWraps {
            return cleanMerged(normalized, trimWhitespace: trimWhitespace, collapseBlankLines: collapseBlankLines)
        }

        let lines = normalized.components(separatedBy: "\n")
        var output: [String] = []
        var sawBlank = false
        for line in lines {
            let processed = trimWhitespace ? line.trimmingCharacters(in: .whitespaces) : line
            if processed.trimmingCharacters(in: .whitespaces).isEmpty {
                if collapseBlankLines {
                    if !output.isEmpty && !sawBlank {
                        sawBlank = true
                    }
                } else {
                    output.append("")
                }
            } else {
                if sawBlank {
                    output.append("")
                    sawBlank = false
                }
                output.append(processed)
            }
        }
        return output.joined(separator: "\n")
    }

    private static func cleanMerged(
        _ normalized: String,
        trimWhitespace: Bool,
        collapseBlankLines: Bool
    ) -> String {
        let rawLines = normalized.components(separatedBy: "\n")
        var resultParagraphs: [String] = []
        var currentLine = ""

        func flushCurrent() {
            let trimmed = trimWhitespace ? currentLine.trimmingCharacters(in: .whitespaces) : currentLine
            if !trimmed.isEmpty {
                resultParagraphs.append(trimmed)
            }
            currentLine = ""
        }

        for line in rawLines {
            let rightTrimmed = line.replacingOccurrences(of: #"\s+$"#, with: "", options: .regularExpression)
            if rightTrimmed.trimmingCharacters(in: .whitespaces).isEmpty {
                flushCurrent()
                if !collapseBlankLines && !resultParagraphs.isEmpty {
                    resultParagraphs.append("")
                }
                continue
            }

            if isStandaloneStructuredLine(rightTrimmed) {
                flushCurrent()
                resultParagraphs.append(rightTrimmed)
                continue
            }

            let trimmedLine = trimWhitespace ? rightTrimmed.trimmingCharacters(in: .whitespaces) : rightTrimmed
            if currentLine.isEmpty {
                currentLine = trimmedLine
                continue
            }

            if shouldBreakBeforeJoining(previous: currentLine, next: trimmedLine) {
                flushCurrent()
                currentLine = trimmedLine
                continue
            }

            currentLine = joinWrappedLine(previous: currentLine, next: trimmedLine)
        }

        flushCurrent()
        return resultParagraphs.joined(separator: "\n")
    }

    private static func isStandaloneStructuredLine(_ line: String) -> Bool {
        if line.hasPrefix("  ") || line.hasPrefix("\t") {
            return true
        }
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") || trimmed.hasPrefix("• ") || trimmed.hasPrefix("#") {
            return true
        }
        return trimmed.range(of: #"^\d+[\.\)]\s+"#, options: .regularExpression) != nil
    }

    private static func shouldBreakBeforeJoining(previous: String, next: String) -> Bool {
        guard let last = previous.unicodeScalars.last else { return false }
        let terminalPunctuation = CharacterSet(charactersIn: "。！？；：.!?:")
        return terminalPunctuation.contains(last) && isStandaloneStructuredLine(next)
    }

    private static func joinWrappedLine(previous: String, next: String) -> String {
        if previous.hasSuffix("-") && previous.count >= 2,
           let beforeHyphen = previous.dropLast().unicodeScalars.last,
           CharacterSet.letters.contains(beforeHyphen),
           let nextFirst = next.unicodeScalars.first,
           CharacterSet.letters.contains(nextFirst),
           !isCJK(beforeHyphen), !isCJK(nextFirst) {
            return String(previous.dropLast()) + next
        }

        guard let prevLast = previous.unicodeScalars.last,
              let nextFirst = next.unicodeScalars.first else {
            return previous + next
        }

        if isCJK(prevLast) && isCJK(nextFirst) {
            return previous + next
        }
        if isCJK(prevLast) || isCJK(nextFirst) {
            let openOrCloseCJK = CharacterSet(charactersIn: "，。！？；：、（）【】《》「」")
            if openOrCloseCJK.contains(prevLast) || openOrCloseCJK.contains(nextFirst) {
                return previous + next
            }
        }
        return previous + " " + next
    }

    private static func isCJK(_ scalar: UnicodeScalar) -> Bool {
        switch scalar.value {
        case 0x4E00...0x9FFF,
             0x3400...0x4DBF,
             0x3000...0x303F,
             0xFF00...0xFFEF:
            true
        default:
            false
        }
    }
}
