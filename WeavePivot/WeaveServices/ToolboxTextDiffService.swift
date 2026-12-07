import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import Security
import UniformTypeIdentifiers
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif
#if canImport(WeaveKernelCore)
import WeaveKernelCore
#endif

// MARK: - TBX-P2-01: Text Diff Engine (`CollectionDifference` + Inline Diff)

public enum ToolboxDiffLineKind: String, Codable, Sendable, Equatable {
    case unchanged
    case added
    case removed
    case modified
}

public struct ToolboxInlineDiffSegment: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let text: String
    public let isEmphasized: Bool

    public init(id: UUID = UUID(), text: String, isEmphasized: Bool) {
        self.id = id
        self.text = text
        self.isEmphasized = isEmphasized
    }
}

public struct ToolboxDiffRow: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let kind: ToolboxDiffLineKind
    public let leftLineNumber: Int?
    public let rightLineNumber: Int?
    public let leftText: String
    public let rightText: String
    public let leftSegments: [ToolboxInlineDiffSegment]
    public let rightSegments: [ToolboxInlineDiffSegment]

    public init(
        id: UUID = UUID(),
        kind: ToolboxDiffLineKind,
        leftLineNumber: Int?,
        rightLineNumber: Int?,
        leftText: String,
        rightText: String,
        leftSegments: [ToolboxInlineDiffSegment] = [],
        rightSegments: [ToolboxInlineDiffSegment] = []
    ) {
        self.id = id
        self.kind = kind
        self.leftLineNumber = leftLineNumber
        self.rightLineNumber = rightLineNumber
        self.leftText = leftText
        self.rightText = rightText
        self.leftSegments = leftSegments
        self.rightSegments = rightSegments
    }
}

public struct ToolboxDiffOptions: Equatable, Sendable {
    public var ignoreWhitespace: Bool
    public var ignoreCase: Bool
    public var formatJSONFirst: Bool

    public init(
        ignoreWhitespace: Bool = false,
        ignoreCase: Bool = false,
        formatJSONFirst: Bool = false
    ) {
        self.ignoreWhitespace = ignoreWhitespace
        self.ignoreCase = ignoreCase
        self.formatJSONFirst = formatJSONFirst
    }
}

public struct ToolboxDiffResult: Equatable, Sendable {
    public let rows: [ToolboxDiffRow]
    public let addedCount: Int
    public let removedCount: Int
    public let modifiedCount: Int
    public let unchangedCount: Int
    public let unifiedPatch: String
    public let jsonFormatApplied: Bool

    public var hasChanges: Bool {
        addedCount > 0 || removedCount > 0 || modifiedCount > 0
    }
}

public enum ToolboxTextDiffService {
    public static func diff(
        left: String,
        right: String,
        options: ToolboxDiffOptions = ToolboxDiffOptions()
    ) -> ToolboxDiffResult {
        var preparedLeft = left
        var preparedRight = right
        var jsonApplied = false

        if options.formatJSONFirst {
            if let formattedL = try? ToolboxStructuredDataService.formatJSON(left, sortedKeys: true),
               let formattedR = try? ToolboxStructuredDataService.formatJSON(right, sortedKeys: true) {
                preparedLeft = formattedL
                preparedRight = formattedR
                jsonApplied = true
            }
        }

        let leftLines = splitLines(preparedLeft)
        let rightLines = splitLines(preparedRight)

        let leftKeys = leftLines.map { normalizedKey($0, options: options) }
        let rightKeys = rightLines.map { normalizedKey($0, options: options) }

        let difference = rightKeys.difference(from: leftKeys)
        var removedOffsets = Set<Int>()
        var insertedOffsets = Set<Int>()
        for change in difference {
            switch change {
            case .remove(let offset, _, _):
                removedOffsets.insert(offset)
            case .insert(let offset, _, _):
                insertedOffsets.insert(offset)
            }
        }

        var rows: [ToolboxDiffRow] = []
        var i = 0
        var j = 0
        var added = 0
        var removed = 0
        var modified = 0
        var unchanged = 0

        while i < leftLines.count || j < rightLines.count {
            if i < leftLines.count, !removedOffsets.contains(i),
               j < rightLines.count, !insertedOffsets.contains(j) {
                rows.append(ToolboxDiffRow(
                    kind: .unchanged,
                    leftLineNumber: i + 1,
                    rightLineNumber: j + 1,
                    leftText: leftLines[i],
                    rightText: rightLines[j]
                ))
                unchanged += 1
                i += 1
                j += 1
                continue
            }

            var removedBlock: [(Int, String)] = []
            while i < leftLines.count && removedOffsets.contains(i) {
                removedBlock.append((i + 1, leftLines[i]))
                i += 1
            }

            var insertedBlock: [(Int, String)] = []
            while j < rightLines.count && insertedOffsets.contains(j) {
                insertedBlock.append((j + 1, rightLines[j]))
                j += 1
            }

            let pairCount = min(removedBlock.count, insertedBlock.count)
            for k in 0..<pairCount {
                let l = removedBlock[k]
                let r = insertedBlock[k]
                let (lSegs, rSegs) = inlineDiff(left: l.1, right: r.1)
                rows.append(ToolboxDiffRow(
                    kind: .modified,
                    leftLineNumber: l.0,
                    rightLineNumber: r.0,
                    leftText: l.1,
                    rightText: r.1,
                    leftSegments: lSegs,
                    rightSegments: rSegs
                ))
                modified += 1
            }

            if removedBlock.count > pairCount {
                for k in pairCount..<removedBlock.count {
                    let l = removedBlock[k]
                    rows.append(ToolboxDiffRow(
                        kind: .removed,
                        leftLineNumber: l.0,
                        rightLineNumber: nil,
                        leftText: l.1,
                        rightText: ""
                    ))
                    removed += 1
                }
            }

            if insertedBlock.count > pairCount {
                for k in pairCount..<insertedBlock.count {
                    let r = insertedBlock[k]
                    rows.append(ToolboxDiffRow(
                        kind: .added,
                        leftLineNumber: nil,
                        rightLineNumber: r.0,
                        leftText: "",
                        rightText: r.1
                    ))
                    added += 1
                }
            }
        }

        let unified = buildUnifiedPatch(rows: rows)
        return ToolboxDiffResult(
            rows: rows,
            addedCount: added,
            removedCount: removed,
            modifiedCount: modified,
            unchangedCount: unchanged,
            unifiedPatch: unified,
            jsonFormatApplied: jsonApplied
        )
    }

    public static func inlineDiff(
        left: String,
        right: String
    ) -> (left: [ToolboxInlineDiffSegment], right: [ToolboxInlineDiffSegment]) {
        let leftTokens = tokenize(left)
        let rightTokens = tokenize(right)
        let diff = rightTokens.difference(from: leftTokens)
        var removedIdx = Set<Int>()
        var insertedIdx = Set<Int>()
        for change in diff {
            switch change {
            case .remove(let idx, _, _): removedIdx.insert(idx)
            case .insert(let idx, _, _): insertedIdx.insert(idx)
            }
        }
        return (
            collapseSegments(tokens: leftTokens, emphasizedIndices: removedIdx),
            collapseSegments(tokens: rightTokens, emphasizedIndices: insertedIdx)
        )
    }

    private static func splitLines(_ text: String) -> [String] {
        guard !text.isEmpty else { return [] }
        let normalized = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        return normalized.components(separatedBy: "\n")
    }

    private static func normalizedKey(_ line: String, options: ToolboxDiffOptions) -> String {
        var s = line
        if options.ignoreWhitespace {
            s = s.trimmingCharacters(in: .whitespacesAndNewlines)
            s = s.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        }
        if options.ignoreCase {
            s = s.lowercased()
        }
        return s
    }

    private static func tokenize(_ line: String) -> [String] {
        guard !line.isEmpty else { return [] }
        var tokens: [String] = []
        var buffer = ""
        var bufferIsWord: Bool?

        for ch in line {
            let isWord = ch.isLetter || ch.isNumber || ch == "_"
            if let current = bufferIsWord, current == isWord, !ch.isWhitespace {
                buffer.append(ch)
            } else {
                if !buffer.isEmpty { tokens.append(buffer) }
                if ch.isWhitespace {
                    tokens.append(String(ch))
                    buffer = ""
                    bufferIsWord = nil
                } else {
                    buffer = String(ch)
                    bufferIsWord = isWord
                }
            }
        }
        if !buffer.isEmpty { tokens.append(buffer) }
        return tokens
    }

    private static func collapseSegments(
        tokens: [String],
        emphasizedIndices: Set<Int>
    ) -> [ToolboxInlineDiffSegment] {
        var result: [ToolboxInlineDiffSegment] = []
        var currentText = ""
        var currentFlag: Bool?
        for (idx, token) in tokens.enumerated() {
            let flag = emphasizedIndices.contains(idx)
            if currentFlag == flag {
                currentText += token
            } else {
                if let prevFlag = currentFlag, !currentText.isEmpty {
                    result.append(ToolboxInlineDiffSegment(text: currentText, isEmphasized: prevFlag))
                }
                currentText = token
                currentFlag = flag
            }
        }
        if let prevFlag = currentFlag, !currentText.isEmpty {
            result.append(ToolboxInlineDiffSegment(text: currentText, isEmphasized: prevFlag))
        }
        return result
    }

    private static func buildUnifiedPatch(rows: [ToolboxDiffRow]) -> String {
        var lines: [String] = ["--- original", "+++ modified"]
        for row in rows {
            switch row.kind {
            case .unchanged:
                lines.append(" " + row.leftText)
            case .removed:
                lines.append("-" + row.leftText)
            case .added:
                lines.append("+" + row.rightText)
            case .modified:
                lines.append("-" + row.leftText)
                lines.append("+" + row.rightText)
            }
        }
        return lines.joined(separator: "\n")
    }
}

