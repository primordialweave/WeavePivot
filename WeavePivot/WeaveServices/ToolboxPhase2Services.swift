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

// MARK: - TBX-P2-02: Timestamp & Cron Converter / Explainer

public struct ToolboxTimezoneRow: Identifiable, Equatable, Sendable {
    public let id: String
    public let identifier: String
    public let labelKey: String
    public let offsetLabel: String
    public let formattedDateTime: String
}

public struct ToolboxTimestampSnapshot: Equatable, Sendable {
    public let date: Date
    public let detectedUnit: String
    public let unixSeconds: String
    public let unixMilliseconds: String
    public let unixMicroseconds: String
    public let iso8601UTC: String
    public let iso8601Local: String
    public let rfc2822: String
    public let relativeDescription: String
    public let timezones: [ToolboxTimezoneRow]
}

public struct ToolboxCronNextRun: Identifiable, Equatable, Sendable {
    public let id: Int
    public let date: Date
    public let formatted: String
    public let relative: String
}

public struct ToolboxCronEvaluation: Equatable, Sendable {
    public let normalizedExpression: String
    public let descriptionZH: String
    public let descriptionEN: String
    public let nextRuns: [ToolboxCronNextRun]
}

public enum ToolboxCronError: LocalizedError, Equatable, Sendable {
    case invalidFieldCount(Int)
    case invalidField(name: String, raw: String)
    case noUpcomingMatch

    public var errorDescription: String? {
        switch self {
        case .invalidFieldCount(let count):
            "Expected 5 Cron fields (min hour dom month dow), got \(count)"
        case .invalidField(let name, let raw):
            "Invalid \(name) field: \(raw)"
        case .noUpcomingMatch:
            "No matching trigger date within the next 8 years"
        }
    }
}

public enum ToolboxTimestampCronService {
    private static let timezoneSpecs: [(id: String, labelKey: String)] = [
        ("LOCAL", "toolbox.time.tz.local"),
        ("UTC", "toolbox.time.tz.utc"),
        ("Asia/Shanghai", "toolbox.time.tz.shanghai"),
        ("Asia/Tokyo", "toolbox.time.tz.tokyo"),
        ("America/New_York", "toolbox.time.tz.newYork"),
        ("America/Los_Angeles", "toolbox.time.tz.losAngeles"),
        ("Europe/London", "toolbox.time.tz.london")
    ]

    public static func looksLikeUnixTimestamp(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count == 10 || trimmed.count == 13 else { return false }
        guard trimmed.allSatisfy(\.isNumber), let value = Int64(trimmed) else { return false }
        if trimmed.count == 10 {
            return value >= 1_000_000_000 && value <= 2_600_000_000
        }
        return value >= 1_000_000_000_000 && value <= 2_600_000_000_000
    }

    public static func looksLikeCronExpression(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              !trimmed.utf8.contains(where: { $0 == 0x0A || $0 == 0x0D }) else { return false }
        if ["@hourly", "@daily", "@weekly", "@monthly", "@yearly"].contains(trimmed.lowercased()) {
            return true
        }
        let parts = trimmed.split(whereSeparator: \.isWhitespace)
        guard parts.count == 5 else { return false }
        let allowed = CharacterSet(charactersIn: "0123456789*/,-?ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz")
        guard parts.allSatisfy({ $0.unicodeScalars.allSatisfy(allowed.contains) }) else { return false }
        let hasCronSyntax = trimmed.contains("*") || trimmed.contains("/") || trimmed.contains("-") || trimmed.contains(",")
        guard hasCronSyntax else { return false }
        if case .success = evaluateCron(trimmed, count: 1) {
            return true
        }
        return false
    }

    public static func parseTimestamp(
        _ raw: String,
        referenceNow: Date = Date(),
        isChinese: Bool = true
    ) -> ToolboxTimestampSnapshot? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        // 1. Numeric Unix timestamp (seconds, ms, us, ns)
        if let numeric = Double(trimmed), numeric.isFinite {
            let absVal = abs(numeric)
            let seconds: TimeInterval
            let unit: String
            if absVal >= 1_000_000_000_000_000_000 {
                seconds = numeric / 1_000_000_000.0
                unit = "ns"
            } else if absVal >= 1_000_000_000_000_000 {
                seconds = numeric / 1_000_000.0
                unit = "µs"
            } else if absVal >= 1_000_000_000_000 {
                seconds = numeric / 1_000.0
                unit = "ms"
            } else {
                seconds = numeric
                unit = "s"
            }
            return snapshot(for: Date(timeIntervalSince1970: seconds), detectedUnit: unit, referenceNow: referenceNow, isChinese: isChinese)
        }

        // 2. ISO 8601 (with or without fractional seconds)
        let isoFrac = ISO8601DateFormatter()
        isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = isoFrac.date(from: trimmed) {
            return snapshot(for: d, detectedUnit: "ISO 8601", referenceNow: referenceNow, isChinese: isChinese)
        }
        let isoBasic = ISO8601DateFormatter()
        isoBasic.formatOptions = [.withInternetDateTime]
        if let d = isoBasic.date(from: trimmed) {
            return snapshot(for: d, detectedUnit: "ISO 8601", referenceNow: referenceNow, isChinese: isChinese)
        }

        // 3. Common date-time formats (Local & RFC 2822)
        let formats = [
            "yyyy-MM-dd HH:mm:ss.SSS",
            "yyyy-MM-dd HH:mm:ss",
            "yyyy-MM-dd'T'HH:mm:ss",
            "yyyy/MM/dd HH:mm:ss",
            "yyyy-MM-dd HH:mm",
            "yyyy-MM-dd",
            "EEE, dd MMM yyyy HH:mm:ss Z"
        ]
        for fmt in formats {
            let df = DateFormatter()
            df.locale = Locale(identifier: "en_US_POSIX")
            df.timeZone = fmt.contains("Z") ? TimeZone(secondsFromGMT: 0) : .current
            df.dateFormat = fmt
            if let d = df.date(from: trimmed) {
                return snapshot(for: d, detectedUnit: fmt.contains("Z") ? "RFC 2822" : "DateTime", referenceNow: referenceNow, isChinese: isChinese)
            }
        }

        return nil
    }

    public static func snapshot(
        for date: Date,
        detectedUnit: String = "s",
        referenceNow: Date = Date(),
        isChinese: Bool = true
    ) -> ToolboxTimestampSnapshot {
        let secs = Int64(date.timeIntervalSince1970.rounded(.towardZero))
        let millis = Int64((date.timeIntervalSince1970 * 1_000.0).rounded())
        let micros = Int64((date.timeIntervalSince1970 * 1_000_000.0).rounded())

        let isoUTC = ISO8601DateFormatter()
        isoUTC.timeZone = TimeZone(secondsFromGMT: 0)
        isoUTC.formatOptions = [.withInternetDateTime]

        let isoLocal = ISO8601DateFormatter()
        isoLocal.timeZone = .current
        isoLocal.formatOptions = [.withInternetDateTime]

        let rfc = DateFormatter()
        rfc.locale = Locale(identifier: "en_US_POSIX")
        rfc.timeZone = TimeZone(secondsFromGMT: 0)
        rfc.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"

        let rows: [ToolboxTimezoneRow] = timezoneSpecs.compactMap { spec in
            let tz: TimeZone
            if spec.id == "LOCAL" {
                tz = .current
            } else if let resolved = TimeZone(identifier: spec.id) {
                tz = resolved
            } else {
                return nil
            }
            let df = DateFormatter()
            df.locale = Locale(identifier: "en_US_POSIX")
            df.timeZone = tz
            df.dateFormat = "yyyy-MM-dd HH:mm:ss"

            let offsetSec = tz.secondsFromGMT(for: date)
            let sign = offsetSec >= 0 ? "+" : "-"
            let absMin = abs(offsetSec) / 60
            let offsetStr = String(format: "UTC%@%02d:%02d", sign, absMin / 60, absMin % 60)

            return ToolboxTimezoneRow(
                id: spec.id,
                identifier: tz.identifier,
                labelKey: spec.labelKey,
                offsetLabel: offsetStr,
                formattedDateTime: df.string(from: date)
            )
        }

        return ToolboxTimestampSnapshot(
            date: date,
            detectedUnit: detectedUnit,
            unixSeconds: String(secs),
            unixMilliseconds: String(millis),
            unixMicroseconds: String(micros),
            iso8601UTC: isoUTC.string(from: date),
            iso8601Local: isoLocal.string(from: date),
            rfc2822: rfc.string(from: date),
            relativeDescription: formatRelative(date, relativeTo: referenceNow, isChinese: isChinese),
            timezones: rows
        )
    }

    // MARK: - 5-Field Cron Engine

    private struct CronSchedule {
        let minutes: Set<Int>
        let hours: Set<Int>
        let daysOfMonth: Set<Int>
        let months: Set<Int>
        let daysOfWeek: Set<Int> // 0 = Sun ... 6 = Sat
        let domWildcard: Bool
        let dowWildcard: Bool
    }

    public static func evaluateCron(
        _ rawExpression: String,
        count: Int = 5,
        after startDate: Date = Date(),
        timeZone: TimeZone = .current,
        isChinese: Bool = true
    ) -> Result<ToolboxCronEvaluation, ToolboxCronError> {
        let expanded = expandCronMacro(rawExpression.trimmingCharacters(in: .whitespacesAndNewlines))
        let fields = expanded.split(whereSeparator: \.isWhitespace).map(String.init)
        guard fields.count == 5 else {
            return .failure(.invalidFieldCount(fields.count))
        }

        let monthAliases = ["JAN": 1, "FEB": 2, "MAR": 3, "APR": 4, "MAY": 5, "JUN": 6,
                            "JUL": 7, "AUG": 8, "SEP": 9, "OCT": 10, "NOV": 11, "DEC": 12]
        let dowAliases = ["SUN": 0, "MON": 1, "TUE": 2, "WED": 3, "THU": 4, "FRI": 5, "SAT": 6]

        guard let minutes = parseCronField(fields[0], min: 0, max: 59, aliases: [:]) else {
            return .failure(.invalidField(name: "minute", raw: fields[0]))
        }
        guard let hours = parseCronField(fields[1], min: 0, max: 23, aliases: [:]) else {
            return .failure(.invalidField(name: "hour", raw: fields[1]))
        }
        guard let doms = parseCronField(fields[2], min: 1, max: 31, aliases: [:]) else {
            return .failure(.invalidField(name: "day-of-month", raw: fields[2]))
        }
        guard let months = parseCronField(fields[3], min: 1, max: 12, aliases: monthAliases) else {
            return .failure(.invalidField(name: "month", raw: fields[3]))
        }
        guard let rawDows = parseCronField(fields[4], min: 0, max: 7, aliases: dowAliases) else {
            return .failure(.invalidField(name: "day-of-week", raw: fields[4]))
        }
        let dows = Set(rawDows.map { $0 == 7 ? 0 : $0 })

        let schedule = CronSchedule(
            minutes: minutes,
            hours: hours,
            daysOfMonth: doms,
            months: months,
            daysOfWeek: dows,
            domWildcard: fields[2] == "*" || fields[2] == "?",
            dowWildcard: fields[4] == "*" || fields[4] == "?"
        )

        let runs = computeNextRuns(schedule: schedule, count: max(1, count), after: startDate, timeZone: timeZone, isChinese: isChinese)
        guard !runs.isEmpty else {
            return .failure(.noUpcomingMatch)
        }

        let (zh, en) = describeCron(fields: fields)
        return .success(ToolboxCronEvaluation(
            normalizedExpression: fields.joined(separator: " "),
            descriptionZH: zh,
            descriptionEN: en,
            nextRuns: runs
        ))
    }

    private static func expandCronMacro(_ raw: String) -> String {
        switch raw.lowercased() {
        case "@yearly", "@annually": "0 0 1 1 *"
        case "@monthly": "0 0 1 * *"
        case "@weekly": "0 0 * * 0"
        case "@daily", "@midnight": "0 0 * * *"
        case "@hourly": "0 * * * *"
        default: raw
        }
    }

    private static func parseCronField(
        _ raw: String,
        min minVal: Int,
        max maxVal: Int,
        aliases: [String: Int]
    ) -> Set<Int>? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed == "*" || trimmed == "?" {
            return Set(minVal...maxVal)
        }

        var result = Set<Int>()
        for segment in trimmed.split(separator: ",", omittingEmptySubsequences: false) {
            let part = String(segment)
            guard !part.isEmpty else { return nil }
            let stepParts = part.split(separator: "/", omittingEmptySubsequences: false)
            guard stepParts.count == 1 || stepParts.count == 2 else { return nil }

            let step: Int
            if stepParts.count == 2 {
                guard let parsedStep = Int(stepParts[1]), parsedStep > 0 else { return nil }
                step = parsedStep
            } else {
                step = 1
            }

            let rangeExpr = String(stepParts[0])
            if rangeExpr == "*" {
                var v = minVal
                while v <= maxVal {
                    result.insert(v)
                    v += step
                }
            } else if rangeExpr.contains("-") {
                let bounds = rangeExpr.split(separator: "-", omittingEmptySubsequences: false)
                guard bounds.count == 2,
                      let lo = parseCronAtom(String(bounds[0]), aliases: aliases),
                      let hi = parseCronAtom(String(bounds[1]), aliases: aliases),
                      lo >= minVal, hi <= maxVal, lo <= hi else {
                    return nil
                }
                var v = lo
                while v <= hi {
                    result.insert(v)
                    v += step
                }
            } else {
                guard let single = parseCronAtom(rangeExpr, aliases: aliases),
                      single >= minVal, single <= maxVal else {
                    return nil
                }
                if stepParts.count == 2 {
                    var v = single
                    while v <= maxVal {
                        result.insert(v)
                        v += step
                    }
                } else {
                    result.insert(single)
                }
            }
        }
        return result.isEmpty ? nil : result
    }

    private static func parseCronAtom(_ token: String, aliases: [String: Int]) -> Int? {
        if let mapped = aliases[token.uppercased()] { return mapped }
        return Int(token)
    }

    private static func computeNextRuns(
        schedule: CronSchedule,
        count: Int,
        after startDate: Date,
        timeZone: TimeZone,
        isChinese: Bool
    ) -> [ToolboxCronNextRun] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone

        // Start from the next whole minute strictly after startDate
        let truncated = calendar.date(
            bySetting: .second,
            value: 0,
            of: startDate
        ) ?? startDate
        var candidate = calendar.date(byAdding: .minute, value: 1, to: truncated) ?? startDate.addingTimeInterval(60)

        let maxYear = calendar.component(.year, from: startDate) + 8
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = timeZone
        df.dateFormat = "yyyy-MM-dd HH:mm (EEE)"

        var runs: [ToolboxCronNextRun] = []
        var iterations = 0
        let maxIterations = 250_000

        while runs.count < count && iterations < maxIterations {
            iterations += 1
            let comps = calendar.dateComponents([.year, .month, .day, .hour, .minute, .weekday], from: candidate)
            guard let year = comps.year, year <= maxYear,
                  let month = comps.month,
                  let day = comps.day,
                  let hour = comps.hour,
                  let minute = comps.minute,
                  let weekday = comps.weekday else {
                break
            }

            if !schedule.months.contains(month) {
                var nextComps = DateComponents()
                nextComps.year = month == 12 ? year + 1 : year
                nextComps.month = month == 12 ? 1 : month + 1
                nextComps.day = 1
                nextComps.hour = 0
                nextComps.minute = 0
                guard let jumped = calendar.date(from: nextComps) else { break }
                candidate = jumped
                continue
            }

            let cronDow = weekday - 1 // Calendar weekday: 1=Sun -> 0=Sun
            let domMatch = schedule.daysOfMonth.contains(day)
            let dowMatch = schedule.daysOfWeek.contains(cronDow)
            let dayMatches: Bool
            if schedule.domWildcard && schedule.dowWildcard {
                dayMatches = true
            } else if schedule.domWildcard {
                dayMatches = dowMatch
            } else if schedule.dowWildcard {
                dayMatches = domMatch
            } else {
                dayMatches = domMatch || dowMatch
            }

            if !dayMatches {
                guard let nextDay = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: candidate)) else { break }
                candidate = nextDay
                continue
            }

            if !schedule.hours.contains(hour) {
                var nextComps = calendar.dateComponents([.year, .month, .day, .hour], from: candidate)
                nextComps.minute = 0
                nextComps.second = 0
                guard let baseHour = calendar.date(from: nextComps),
                      let jumped = calendar.date(byAdding: .hour, value: 1, to: baseHour) else { break }
                candidate = jumped
                continue
            }

            if !schedule.minutes.contains(minute) {
                guard let jumped = calendar.date(byAdding: .minute, value: 1, to: candidate) else { break }
                candidate = jumped
                continue
            }

            runs.append(ToolboxCronNextRun(
                id: runs.count + 1,
                date: candidate,
                formatted: df.string(from: candidate),
                relative: formatRelative(candidate, relativeTo: startDate, isChinese: isChinese)
            ))
            guard let nextMinute = calendar.date(byAdding: .minute, value: 1, to: candidate) else { break }
            candidate = nextMinute
        }

        return runs
    }

    private static func describeCron(fields: [String]) -> (zh: String, en: String) {
        let min = fields[0], hour = fields[1], dom = fields[2], month = fields[3], dow = fields[4]

        // Crisp natural descriptions for common schedules
        if min == "*" && hour == "*" && dom == "*" && month == "*" && dow == "*" {
            return ("每分钟触发一次", "Every minute")
        }
        if min.hasPrefix("*/") && hour == "*" && dom == "*" && month == "*" && dow == "*" {
            let n = String(min.dropFirst(2))
            return ("每 \(n) 分钟触发一次", "Every \(n) minutes")
        }
        if let m = Int(min), hour == "*" && dom == "*" && month == "*" && dow == "*" {
            return (String(format: "每小时第 %02d 分触发", m), String(format: "Every hour at minute %02d", m))
        }
        if let m = Int(min), hour.hasPrefix("*/") && dom == "*" && month == "*" && dow == "*" {
            let h = String(hour.dropFirst(2))
            return (String(format: "每 %@ 小时第 %02d 分触发", h, m), String(format: "Every %@ hours at :%02d", h, m))
        }
        if let m = Int(min), let h = Int(hour), dom == "*" && month == "*" && dow == "*" {
            return (String(format: "每天 %02d:%02d 触发", h, m), String(format: "Every day at %02d:%02d", h, m))
        }
        if let m = Int(min), let h = Int(hour), dom == "*" && month == "*" && (dow == "1-5" || dow.uppercased() == "MON-FRI") {
            return (String(format: "工作日（周一至周五）%02d:%02d 触发", h, m), String(format: "Weekdays (Mon–Fri) at %02d:%02d", h, m))
        }
        if let m = Int(min), let h = Int(hour), dom != "*" && month == "*" && dow == "*" {
            return (String(format: "每月 %@ 日 %02d:%02d 触发", dom, h, m), String(format: "Day %@ of every month at %02d:%02d", dom, h, m))
        }

        let zh = "分[\(min)] · 时[\(hour)] · 日[\(dom)] · 月[\(month)] · 周[\(dow)]"
        let en = "Min[\(min)] · Hour[\(hour)] · Day[\(dom)] · Month[\(month)] · Weekday[\(dow)]"
        return (zh, en)
    }

    private static func formatRelative(_ date: Date, relativeTo now: Date, isChinese: Bool) -> String {
        let delta = date.timeIntervalSince(now)
        let absSec = Int(abs(delta).rounded())
        if absSec < 5 {
            return isChinese ? "刚刚 / 现在" : "Just now"
        }
        let unitText: String
        if absSec < 60 {
            unitText = isChinese ? "\(absSec) 秒" : "\(absSec)s"
        } else if absSec < 3600 {
            let m = absSec / 60
            unitText = isChinese ? "\(m) 分钟" : "\(m)m"
        } else if absSec < 86_400 {
            let h = absSec / 3600
            let m = (absSec % 3600) / 60
            unitText = isChinese
                ? (m > 0 ? "\(h) 小时 \(m) 分" : "\(h) 小时")
                : (m > 0 ? "\(h)h \(m)m" : "\(h)h")
        } else {
            let d = absSec / 86_400
            let h = (absSec % 86_400) / 3600
            unitText = isChinese
                ? (h > 0 ? "\(d) 天 \(h) 小时" : "\(d) 天")
                : (h > 0 ? "\(d)d \(h)h" : "\(d)d")
        }
        if delta >= 0 {
            return isChinese ? "\(unitText)后" : "in \(unitText)"
        } else {
            return isChinese ? "\(unitText)前" : "\(unitText) ago"
        }
    }
}

// MARK: - TBX-P2-03: Streaming File/Text Checksums & Cryptographic Random Generator

public enum ToolboxHashAlgorithm: String, CaseIterable, Codable, Sendable, Identifiable {
    case sha256 = "SHA-256"
    case sha512 = "SHA-512"
    case sha384 = "SHA-384"
    case sha1 = "SHA-1"
    case md5 = "MD5"

    public var id: String { rawValue }
}

public struct ToolboxHashDigestSet: Equatable, Sendable {
    public let sourceLabel: String
    public let byteCount: Int64
    public let sha256: String
    public let sha512: String
    public let sha384: String
    public let sha1: String
    public let md5: String

    public func value(for algorithm: ToolboxHashAlgorithm) -> String {
        switch algorithm {
        case .sha256: sha256
        case .sha512: sha512
        case .sha384: sha384
        case .sha1: sha1
        case .md5: md5
        }
    }
}

public enum ToolboxRandomMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case uuidV4
    case uuidV7
    case password
    case hexToken
    case base64URLToken

    public var id: String { rawValue }
}

public struct ToolboxPasswordOptions: Equatable, Sendable {
    public var length: Int
    public var includeUppercase: Bool
    public var includeLowercase: Bool
    public var includeDigits: Bool
    public var includeSymbols: Bool
    public var excludeAmbiguous: Bool

    public init(
        length: Int = 20,
        includeUppercase: Bool = true,
        includeLowercase: Bool = true,
        includeDigits: Bool = true,
        includeSymbols: Bool = true,
        excludeAmbiguous: Bool = true
    ) {
        self.length = length
        self.includeUppercase = includeUppercase
        self.includeLowercase = includeLowercase
        self.includeDigits = includeDigits
        self.includeSymbols = includeSymbols
        self.excludeAmbiguous = excludeAmbiguous
    }
}

public enum ToolboxHashAndRandomService {
    public static func looksLikeHexChecksum(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard [32, 40, 64, 96, 128].contains(trimmed.count) else { return false }
        return trimmed.allSatisfy { $0.isHexDigit }
    }

    public static func hash(data: Data, sourceLabel: String = "Text") -> ToolboxHashDigestSet {
        ToolboxHashDigestSet(
            sourceLabel: sourceLabel,
            byteCount: Int64(data.count),
            sha256: hexString(SHA256.hash(data: data)),
            sha512: hexString(SHA512.hash(data: data)),
            sha384: hexString(SHA384.hash(data: data)),
            sha1: hexString(Insecure.SHA1.hash(data: data)),
            md5: hexString(Insecure.MD5.hash(data: data))
        )
    }

    /// Streams a file in 1 MB chunks so multi-GB archives use constant memory.
    public static func hash(fileURL: URL) throws -> ToolboxHashDigestSet {
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }

        var h256 = SHA256()
        var h512 = SHA512()
        var h384 = SHA384()
        var h1 = Insecure.SHA1()
        var hMD5 = Insecure.MD5()
        var totalBytes: Int64 = 0

        let chunkSize = 1_048_576
        while true {
            let chunk = try handle.read(upToCount: chunkSize)
            guard let chunk, !chunk.isEmpty else { break }
            totalBytes += Int64(chunk.count)
            h256.update(data: chunk)
            h512.update(data: chunk)
            h384.update(data: chunk)
            h1.update(data: chunk)
            hMD5.update(data: chunk)
        }

        return ToolboxHashDigestSet(
            sourceLabel: fileURL.lastPathComponent,
            byteCount: totalBytes,
            sha256: hexString(h256.finalize()),
            sha512: hexString(h512.finalize()),
            sha384: hexString(h384.finalize()),
            sha1: hexString(h1.finalize()),
            md5: hexString(hMD5.finalize())
        )
    }

    public static func match(
        expected rawExpected: String,
        against digests: ToolboxHashDigestSet
    ) -> ToolboxHashAlgorithm? {
        let cleaned = rawExpected
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        guard !cleaned.isEmpty else { return nil }
        for algo in ToolboxHashAlgorithm.allCases {
            if digests.value(for: algo) == cleaned {
                return algo
            }
        }
        return nil
    }

    // MARK: - Cryptographic Random Generators

    public static func secureRandomBytes(count: Int) -> [UInt8] {
        let safeCount = max(1, count)
        var bytes = [UInt8](repeating: 0, count: safeCount)
        let status = SecRandomCopyBytes(kSecRandomDefault, safeCount, &bytes)
        if status != errSecSuccess {
            for i in 0..<safeCount {
                bytes[i] = UInt8.random(in: 0...255)
            }
        }
        return bytes
    }

    public static func generateUUIDv4() -> String {
        var bytes = secureRandomBytes(count: 16)
        bytes[6] = (bytes[6] & 0x0F) | 0x40 // version 4
        bytes[8] = (bytes[8] & 0x3F) | 0x80 // RFC 4122 / 9562 variant 10xx
        return formatUUID(bytes)
    }

    /// Generates an RFC 9562 time-ordered UUID v7 using a 48-bit Unix millisecond timestamp + CSPRNG bits.
    public static func generateUUIDv7(date: Date = Date()) -> String {
        let unixMs = UInt64(max(0, Int64((date.timeIntervalSince1970 * 1_000.0).rounded(.towardZero))))
        var bytes = secureRandomBytes(count: 16)
        bytes[0] = UInt8((unixMs >> 40) & 0xFF)
        bytes[1] = UInt8((unixMs >> 32) & 0xFF)
        bytes[2] = UInt8((unixMs >> 24) & 0xFF)
        bytes[3] = UInt8((unixMs >> 16) & 0xFF)
        bytes[4] = UInt8((unixMs >> 8) & 0xFF)
        bytes[5] = UInt8(unixMs & 0xFF)
        bytes[6] = (bytes[6] & 0x0F) | 0x70 // version 7
        bytes[8] = (bytes[8] & 0x3F) | 0x80 // variant 10xx
        return formatUUID(bytes)
    }

    public static func generatePassword(options: ToolboxPasswordOptions) -> (value: String, entropyBits: Double) {
        let ambiguous = Set("0O1lI|`'\"")
        let filter: (String) -> [Character] = { chars in
            options.excludeAmbiguous ? chars.filter { !ambiguous.contains($0) } : Array(chars)
        }

        var pools: [[Character]] = []
        if options.includeUppercase { pools.append(filter("ABCDEFGHIJKLMNOPQRSTUVWXYZ")) }
        if options.includeLowercase { pools.append(filter("abcdefghijklmnopqrstuvwxyz")) }
        if options.includeDigits { pools.append(filter("0123456789")) }
        if options.includeSymbols { pools.append(filter("!@#$%^&*()-_=+[]{}?")) }
        if pools.isEmpty {
            pools.append(filter("abcdefghijklmnopqrstuvwxyz0123456789"))
        }

        let combined = pools.flatMap { $0 }
        let targetLen = max(4, min(128, options.length))
        var chars: [Character] = []
        chars.reserveCapacity(targetLen)

        // Ensure at least one character from each enabled class
        for pool in pools where !pool.isEmpty && chars.count < targetLen {
            chars.append(pool[secureUniformIndex(upperBound: pool.count)])
        }
        while chars.count < targetLen {
            chars.append(combined[secureUniformIndex(upperBound: combined.count)])
        }

        // CSPRNG Fisher-Yates shuffle
        if chars.count > 1 {
            for i in stride(from: chars.count - 1, through: 1, by: -1) {
                let j = secureUniformIndex(upperBound: i + 1)
                if i != j { chars.swapAt(i, j) }
            }
        }

        let entropy = Double(targetLen) * log2(Double(max(2, combined.count)))
        return (String(chars), entropy)
    }

    public static func generateToken(byteCount: Int, base64URL: Bool) -> String {
        let clamped = max(8, min(128, byteCount))
        let bytes = secureRandomBytes(count: clamped)
        if base64URL {
            return Data(bytes)
                .base64EncodedString()
                .replacingOccurrences(of: "+", with: "-")
                .replacingOccurrences(of: "/", with: "_")
                .replacingOccurrences(of: "=", with: "")
        }
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    public static func generateBatch(
        mode: ToolboxRandomMode,
        count: Int,
        passwordOptions: ToolboxPasswordOptions = ToolboxPasswordOptions(),
        tokenByteCount: Int = 32
    ) -> (lines: [String], entropyBits: Double) {
        let safeCount = max(1, min(50, count))
        switch mode {
        case .uuidV4:
            return ((0..<safeCount).map { _ in generateUUIDv4() }, 122.0)
        case .uuidV7:
            return ((0..<safeCount).map { _ in generateUUIDv7() }, 74.0)
        case .password:
            var entropy = 0.0
            let list = (0..<safeCount).map { _ -> String in
                let res = generatePassword(options: passwordOptions)
                entropy = res.entropyBits
                return res.value
            }
            return (list, entropy)
        case .hexToken:
            let bytes = max(8, min(128, tokenByteCount))
            return ((0..<safeCount).map { _ in generateToken(byteCount: bytes, base64URL: false) }, Double(bytes * 8))
        case .base64URLToken:
            let bytes = max(8, min(128, tokenByteCount))
            return ((0..<safeCount).map { _ in generateToken(byteCount: bytes, base64URL: true) }, Double(bytes * 8))
        }
    }

    private static func secureUniformIndex(upperBound: Int) -> Int {
        guard upperBound > 1 else { return 0 }
        let bound = UInt32(upperBound)
        let threshold = UInt32.max - (UInt32.max % bound)
        while true {
            let bytes = secureRandomBytes(count: 4)
            let value = (UInt32(bytes[0]) << 24)
                | (UInt32(bytes[1]) << 16)
                | (UInt32(bytes[2]) << 8)
                | UInt32(bytes[3])
            if value < threshold {
                return Int(value % bound)
            }
        }
    }

    private static func formatUUID(_ b: [UInt8]) -> String {
        String(
            format: "%02x%02x%02x%02x-%02x%02x-%02x%02x-%02x%02x-%02x%02x%02x%02x%02x%02x",
            b[0], b[1], b[2], b[3], b[4], b[5], b[6], b[7],
            b[8], b[9], b[10], b[11], b[12], b[13], b[14], b[15]
        )
    }

    private static func hexString<D: Digest>(_ digest: D) -> String {
        digest.map { String(format: "%02x", $0) }.joined()
    }
}

// MARK: - TBX-P2-04: Regular Expression Laboratory

public struct ToolboxRegexOptions: Equatable, Sendable {
    public var caseInsensitive: Bool
    public var anchorsMatchLines: Bool
    public var dotMatchesLineSeparators: Bool

    public init(
        caseInsensitive: Bool = false,
        anchorsMatchLines: Bool = true,
        dotMatchesLineSeparators: Bool = false
    ) {
        self.caseInsensitive = caseInsensitive
        self.anchorsMatchLines = anchorsMatchLines
        self.dotMatchesLineSeparators = dotMatchesLineSeparators
    }

    var nsOptions: NSRegularExpression.Options {
        var opts: NSRegularExpression.Options = []
        if caseInsensitive { opts.insert(.caseInsensitive) }
        if anchorsMatchLines { opts.insert(.anchorsMatchLines) }
        if dotMatchesLineSeparators { opts.insert(.dotMatchesLineSeparators) }
        return opts
    }
}

public struct ToolboxRegexCaptureGroup: Identifiable, Equatable, Sendable {
    public let id: Int
    public let index: Int
    public let value: String?
    public let location: Int
    public let length: Int
}

public struct ToolboxRegexMatchItem: Identifiable, Equatable, Sendable {
    public let id: Int
    public let fullMatch: String
    public let location: Int
    public let length: Int
    public let groups: [ToolboxRegexCaptureGroup]
}

public struct ToolboxRegexResult: Equatable, Sendable {
    public let isValid: Bool
    public let errorMessage: String?
    public let totalMatchCount: Int
    public let matches: [ToolboxRegexMatchItem]
    public let replacedText: String

    public init(
        isValid: Bool,
        errorMessage: String? = nil,
        totalMatchCount: Int = 0,
        matches: [ToolboxRegexMatchItem] = [],
        replacedText: String = ""
    ) {
        self.isValid = isValid
        self.errorMessage = errorMessage
        self.totalMatchCount = totalMatchCount
        self.matches = matches
        self.replacedText = replacedText
    }
}

public struct ToolboxRegexPreset: Identifiable, Equatable, Sendable {
    public let id: String
    public let labelKey: String
    public let pattern: String
    public let sampleText: String
    public let replacementTemplate: String
}

public enum ToolboxRegexLabService {
    public static let presets: [ToolboxRegexPreset] = [
        ToolboxRegexPreset(
            id: "email",
            labelKey: "toolbox.regex.preset.email",
            pattern: #"([A-Za-z0-9._%+\-]+)@([A-Za-z0-9.\-]+\.[A-Za-z]{2,})"#,
            sampleText: "owner: dev@weavepivot.local, ops: alerts+prod@example.com",
            replacementTemplate: "$1@[REDACTED]"
        ),
        ToolboxRegexPreset(
            id: "ipv4",
            labelKey: "toolbox.regex.preset.ipv4",
            pattern: #"\b((?:25[0-5]|2[0-4]\d|1?\d?\d)\.){3}(?:25[0-5]|2[0-4]\d|1?\d?\d)\b"#,
            sampleText: "gateway 192.168.1.1 -> node 10.0.4.25 (invalid 999.1.1.1)",
            replacementTemplate: "[IP]"
        ),
        ToolboxRegexPreset(
            id: "url",
            labelKey: "toolbox.regex.preset.url",
            pattern: #"https?://([A-Za-z0-9.\-]+)(/[^\s"'<>]*)?"#,
            sampleText: "Docs: https://weavepivot.example/docs/v1 and http://localhost:8080/api",
            replacementTemplate: "host=$1"
        ),
        ToolboxRegexPreset(
            id: "isoDate",
            labelKey: "toolbox.regex.preset.isoDate",
            pattern: #"(\d{4})-(\d{2})-(\d{2})"#,
            sampleText: "release: 2026-12-02, archive: 2025-07-19",
            replacementTemplate: "$1/$2/$3"
        ),
        ToolboxRegexPreset(
            id: "secret",
            labelKey: "toolbox.regex.preset.secret",
            pattern: #"\b(sk-[A-Za-z0-9_\-]{12,}|ghp_[A-Za-z0-9]{16,})\b"#,
            sampleText: "TOKEN=sk-demo_1234567890abcdef KEY=ghp_0123456789abcdef1234",
            replacementTemplate: "[REDACTED_KEY]"
        )
    ]

    public static func evaluate(
        pattern: String,
        text: String,
        replacement: String = "",
        options: ToolboxRegexOptions = ToolboxRegexOptions(),
        maxReturnedMatches: Int = 200
    ) -> ToolboxRegexResult {
        guard !pattern.isEmpty else {
            return ToolboxRegexResult(
                isValid: true,
                errorMessage: nil,
                totalMatchCount: 0,
                matches: [],
                replacedText: text
            )
        }

        if ClipboardAdvancedMatcher.hasCatastrophicBacktrackingRisk(pattern) {
            return ToolboxRegexResult(
                isValid: false,
                errorMessage: "Pattern rejected: potential catastrophic backtracking (ReDoS) risk.",
                totalMatchCount: 0,
                matches: [],
                replacedText: text
            )
        }

        let regex: NSRegularExpression
        do {
            regex = try NSRegularExpression(pattern: pattern, options: options.nsOptions)
        } catch {
            return ToolboxRegexResult(
                isValid: false,
                errorMessage: error.localizedDescription,
                totalMatchCount: 0,
                matches: [],
                replacedText: text
            )
        }

        let nsText = text as NSString
        let fullRange = NSRange(location: 0, length: nsText.length)
        let rawMatches = regex.matches(in: text, options: [], range: fullRange)

        var items: [ToolboxRegexMatchItem] = []
        items.reserveCapacity(min(rawMatches.count, maxReturnedMatches))

        for (idx, match) in rawMatches.prefix(maxReturnedMatches).enumerated() {
            let full = nsText.substring(with: match.range)
            var groups: [ToolboxRegexCaptureGroup] = []
            if match.numberOfRanges > 1 {
                for g in 1..<match.numberOfRanges {
                    let r = match.range(at: g)
                    if r.location != NSNotFound {
                        groups.append(ToolboxRegexCaptureGroup(
                            id: g,
                            index: g,
                            value: nsText.substring(with: r),
                            location: r.location,
                            length: r.length
                        ))
                    } else {
                        groups.append(ToolboxRegexCaptureGroup(
                            id: g,
                            index: g,
                            value: nil,
                            location: -1,
                            length: 0
                        ))
                    }
                }
            }
            items.append(ToolboxRegexMatchItem(
                id: idx + 1,
                fullMatch: full,
                location: match.range.location,
                length: match.range.length,
                groups: groups
            ))
        }

        let replaced = regex.stringByReplacingMatches(
            in: text,
            options: [],
            range: fullRange,
            withTemplate: replacement
        )

        return ToolboxRegexResult(
            isValid: true,
            errorMessage: nil,
            totalMatchCount: rawMatches.count,
            matches: items,
            replacedText: replaced
        )
    }
}

// MARK: - TBX-P2-05: Safe Batch File Rename Engine (Non-Destructive Export + Reversible In-Place)

public enum ToolboxRenameSequencePlacement: String, CaseIterable, Codable, Sendable, Identifiable {
    case suffix
    case prefix
    case replaceName

    public var id: String { rawValue }
}

public enum ToolboxRenameDateMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case none
    case fileModifiedYMD
    case todayYMD

    public var id: String { rawValue }
}

public enum ToolboxRenameCaseMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case keep
    case lowercase
    case uppercase
    case titleCase
    case snakeCase
    case kebabCase

    public var id: String { rawValue }
}

public struct ToolboxBatchRenameRule: Equatable, Sendable {
    public var findText: String = ""
    public var replaceText: String = ""
    public var useRegex: Bool = false
    public var caseSensitive: Bool = false
    public var prefix: String = ""
    public var suffix: String = ""
    public var sequenceEnabled: Bool = false
    public var sequenceStart: Int = 1
    public var sequenceStep: Int = 1
    public var sequencePadding: Int = 3
    public var sequencePlacement: ToolboxRenameSequencePlacement = .suffix
    public var dateMode: ToolboxRenameDateMode = .none
    public var caseMode: ToolboxRenameCaseMode = .keep
    public var preserveExtension: Bool = true

    public init() {}
}

public struct ToolboxBatchRenameItem: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let sourceURL: URL
    public let originalName: String
    public let proposedName: String
    public let changed: Bool
    public let conflictReason: String?

    public init(
        id: UUID = UUID(),
        sourceURL: URL,
        originalName: String,
        proposedName: String,
        changed: Bool,
        conflictReason: String?
    ) {
        self.id = id
        self.sourceURL = sourceURL
        self.originalName = originalName
        self.proposedName = proposedName
        self.changed = changed
        self.conflictReason = conflictReason
    }
}

public struct ToolboxBatchRenamePreview: Equatable, Sendable {
    public let items: [ToolboxBatchRenameItem]
    public let changedCount: Int
    public let conflictCount: Int
    public let regexError: String?

    public init(
        items: [ToolboxBatchRenameItem] = [],
        changedCount: Int = 0,
        conflictCount: Int = 0,
        regexError: String? = nil
    ) {
        self.items = items
        self.changedCount = changedCount
        self.conflictCount = conflictCount
        self.regexError = regexError
    }

    public var canApply: Bool {
        regexError == nil && conflictCount == 0 && changedCount > 0
    }
}

public struct ToolboxRenameUndoEntry: Equatable, Sendable {
    public let currentURL: URL
    public let originalURL: URL
}

public struct ToolboxRenameUndoBatch: Equatable, Sendable {
    public let createdAt: Date
    public let entries: [ToolboxRenameUndoEntry]
}

public enum ToolboxBatchRenameError: LocalizedError, Equatable, Sendable {
    case unresolvedConflicts
    case destinationAlreadyExists(String)
    case missingSource(String)

    public var errorDescription: String? {
        switch self {
        case .unresolvedConflicts:
            "Resolve filename conflicts before applying rename."
        case .destinationAlreadyExists(let name):
            "Target file already exists: \(name)"
        case .missingSource(let name):
            "Source file no longer exists: \(name)"
        }
    }
}

public enum ToolboxBatchRenameService {
    public static func preview(
        urls: [URL],
        rule: ToolboxBatchRenameRule,
        now: Date = Date()
    ) -> ToolboxBatchRenamePreview {
        var compiledRegex: NSRegularExpression?
        if rule.useRegex && !rule.findText.isEmpty {
            if ClipboardAdvancedMatcher.hasCatastrophicBacktrackingRisk(rule.findText) {
                let fallback = urls.map { url in
                    ToolboxBatchRenameItem(
                        sourceURL: url,
                        originalName: url.lastPathComponent,
                        proposedName: url.lastPathComponent,
                        changed: false,
                        conflictReason: nil
                    )
                }
                return ToolboxBatchRenamePreview(
                    items: fallback,
                    changedCount: 0,
                    conflictCount: 0,
                    regexError: "Pattern rejected: potential catastrophic backtracking (ReDoS) risk."
                )
            }
            do {
                let opts: NSRegularExpression.Options = rule.caseSensitive ? [] : [.caseInsensitive]
                compiledRegex = try NSRegularExpression(pattern: rule.findText, options: opts)
            } catch {
                let fallback = urls.map { url in
                    ToolboxBatchRenameItem(
                        sourceURL: url,
                        originalName: url.lastPathComponent,
                        proposedName: url.lastPathComponent,
                        changed: false,
                        conflictReason: nil
                    )
                }
                return ToolboxBatchRenamePreview(
                    items: fallback,
                    changedCount: 0,
                    conflictCount: 0,
                    regexError: error.localizedDescription
                )
            }
        }

        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy-MM-dd"
        let todayStr = df.string(from: now)

        var drafts: [(url: URL, orig: String, proposed: String, issue: String?)] = []
        drafts.reserveCapacity(urls.count)

        for (index, url) in urls.enumerated() {
            let orig = url.lastPathComponent
            let ext = url.pathExtension
            let hasExt = rule.preserveExtension && !ext.isEmpty && orig.count > ext.count + 1
            var stem = hasExt ? String(orig.dropLast(ext.count + 1)) : orig

            // 1. Find & Replace
            if !rule.findText.isEmpty {
                if let regex = compiledRegex {
                    let full = NSRange(location: 0, length: (stem as NSString).length)
                    stem = regex.stringByReplacingMatches(in: stem, options: [], range: full, withTemplate: rule.replaceText)
                } else {
                    let compareOpts: String.CompareOptions = rule.caseSensitive ? [] : [.caseInsensitive]
                    stem = stem.replacingOccurrences(of: rule.findText, with: rule.replaceText, options: compareOpts)
                }
            }

            // 2. Case transform
            stem = applyCaseTransform(stem, mode: rule.caseMode)

            // 3. Date token
            var datePrefix = ""
            switch rule.dateMode {
            case .none:
                break
            case .todayYMD:
                datePrefix = "\(todayStr)_"
            case .fileModifiedYMD:
                let modDate = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? now
                datePrefix = "\(df.string(from: modDate))_"
            }

            // 4. Sequence numbering
            let seqValue = rule.sequenceStart + index * max(1, rule.sequenceStep)
            let padWidth = max(1, min(6, rule.sequencePadding))
            let seqToken = String(format: "%0*d", padWidth, seqValue)

            var composed: String
            if rule.sequenceEnabled {
                switch rule.sequencePlacement {
                case .suffix:
                    composed = "\(datePrefix)\(rule.prefix)\(stem)\(rule.suffix)_\(seqToken)"
                case .prefix:
                    composed = "\(seqToken)_\(datePrefix)\(rule.prefix)\(stem)\(rule.suffix)"
                case .replaceName:
                    composed = "\(datePrefix)\(rule.prefix)\(seqToken)\(rule.suffix)"
                }
            } else {
                composed = "\(datePrefix)\(rule.prefix)\(stem)\(rule.suffix)"
            }

            let proposed = hasExt ? "\(composed).\(ext)" : composed
            var issue: String?
            if proposed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || proposed == "." || proposed == ".." {
                issue = "empty"
            } else if proposed.contains("/") || proposed.contains(":") || proposed.contains("\0") {
                issue = "illegal"
            }

            drafts.append((url, orig, proposed, issue))
        }

        // Detect case-insensitive duplicates within the same output directory / export set
        var seenByDir: [String: Int] = [:]
        for draft in drafts {
            let key = "\(draft.url.deletingLastPathComponent().path.lowercased())::\(draft.proposed.lowercased())"
            seenByDir[key, default: 0] += 1
        }
        var seenFlat: [String: Int] = [:]
        for draft in drafts {
            seenFlat[draft.proposed.lowercased(), default: 0] += 1
        }

        var items: [ToolboxBatchRenameItem] = []
        var changedCount = 0
        var conflictCount = 0
        for draft in drafts {
            let dirKey = "\(draft.url.deletingLastPathComponent().path.lowercased())::\(draft.proposed.lowercased())"
            let dup = (seenByDir[dirKey] ?? 0) > 1 || (seenFlat[draft.proposed.lowercased()] ?? 0) > 1
            let issue = draft.issue ?? (dup ? "duplicate" : nil)
            let changed = draft.proposed != draft.orig
            if changed { changedCount += 1 }
            if issue != nil { conflictCount += 1 }
            items.append(ToolboxBatchRenameItem(
                sourceURL: draft.url,
                originalName: draft.orig,
                proposedName: draft.proposed,
                changed: changed,
                conflictReason: issue
            ))
        }

        return ToolboxBatchRenamePreview(
            items: items,
            changedCount: changedCount,
            conflictCount: conflictCount,
            regexError: nil
        )
    }

    /// 100% Non-destructive: copies files with their new names into a user-selected destination folder.
    public static func exportRenamedCopies(
        items: [ToolboxBatchRenameItem],
        to destinationFolder: URL
    ) throws -> [URL] {
        guard items.allSatisfy({ $0.conflictReason == nil }) else {
            throw ToolboxBatchRenameError.unresolvedConflicts
        }
        let fm = FileManager.default
        try fm.createDirectory(at: destinationFolder, withIntermediateDirectories: true)

        for item in items {
            guard fm.fileExists(atPath: item.sourceURL.path) else {
                throw ToolboxBatchRenameError.missingSource(item.originalName)
            }
            let target = destinationFolder.appendingPathComponent(item.proposedName)
            if fm.fileExists(atPath: target.path) {
                throw ToolboxBatchRenameError.destinationAlreadyExists(item.proposedName)
            }
        }

        var exported: [URL] = []
        exported.reserveCapacity(items.count)
        for item in items {
            let target = destinationFolder.appendingPathComponent(item.proposedName)
            try fm.copyItem(at: item.sourceURL, to: target)
            exported.append(target)
        }
        return exported
    }

    /// Reversible two-phase in-place rename (only invoked when user explicitly chooses in-place rename).
    public static func applyInPlaceRename(
        items: [ToolboxBatchRenameItem]
    ) throws -> ToolboxRenameUndoBatch {
        guard items.allSatisfy({ $0.conflictReason == nil }) else {
            throw ToolboxBatchRenameError.unresolvedConflicts
        }
        let actionable = items.filter(\.changed)
        guard !actionable.isEmpty else {
            return ToolboxRenameUndoBatch(createdAt: Date(), entries: [])
        }

        let pairs = actionable.map { item in
            (
                from: item.sourceURL,
                to: item.sourceURL.deletingLastPathComponent().appendingPathComponent(item.proposedName)
            )
        }
        try performTwoPhaseMove(pairs: pairs)
        let undoEntries = pairs.map { ToolboxRenameUndoEntry(currentURL: $0.to, originalURL: $0.from) }
        return ToolboxRenameUndoBatch(createdAt: Date(), entries: undoEntries)
    }

    public static func undoInPlaceRename(_ batch: ToolboxRenameUndoBatch) throws -> Int {
        guard !batch.entries.isEmpty else { return 0 }
        let pairs = batch.entries.map { (from: $0.currentURL, to: $0.originalURL) }
        try performTwoPhaseMove(pairs: pairs)
        return pairs.count
    }

    private static func performTwoPhaseMove(pairs: [(from: URL, to: URL)]) throws {
        let fm = FileManager.default
        let sourcePathsLower = Set(pairs.map { $0.from.standardizedFileURL.path.lowercased() })

        for pair in pairs {
            guard fm.fileExists(atPath: pair.from.path) else {
                throw ToolboxBatchRenameError.missingSource(pair.from.lastPathComponent)
            }
            let targetLower = pair.to.standardizedFileURL.path.lowercased()
            if !sourcePathsLower.contains(targetLower), fm.fileExists(atPath: pair.to.path) {
                throw ToolboxBatchRenameError.destinationAlreadyExists(pair.to.lastPathComponent)
            }
        }

        // Phase 1: move each source to a unique temporary sibling name
        var staged: [(temp: URL, original: URL, target: URL)] = []
        do {
            for pair in pairs {
                let tempURL = pair.from.deletingLastPathComponent()
                    .appendingPathComponent(".weave-rename-\(UUID().uuidString)")
                try fm.moveItem(at: pair.from, to: tempURL)
                staged.append((temp: tempURL, original: pair.from, target: pair.to))
            }

            // Phase 2: move each staged temp file to final target
            var completed: [(temp: URL, original: URL, target: URL)] = []
            do {
                for entry in staged {
                    try fm.moveItem(at: entry.temp, to: entry.target)
                    completed.append(entry)
                }
            } catch {
                // Best-effort rollback of completed + remaining staged items
                for done in completed {
                    try? fm.moveItem(at: done.target, to: done.original)
                }
                for rem in staged.dropFirst(completed.count) {
                    try? fm.moveItem(at: rem.temp, to: rem.original)
                }
                throw error
            }
        } catch {
            for entry in staged {
                if fm.fileExists(atPath: entry.temp.path) {
                    try? fm.moveItem(at: entry.temp, to: entry.original)
                }
            }
            throw error
        }
    }

    private static func applyCaseTransform(_ stem: String, mode: ToolboxRenameCaseMode) -> String {
        switch mode {
        case .keep:
            return stem
        case .lowercase:
            return stem.lowercased()
        case .uppercase:
            return stem.uppercased()
        case .titleCase:
            return stem.localizedCapitalized
        case .snakeCase:
            return splitWords(stem).map { $0.lowercased() }.joined(separator: "_")
        case .kebabCase:
            return splitWords(stem).map { $0.lowercased() }.joined(separator: "-")
        }
    }

    private static func splitWords(_ text: String) -> [String] {
        let spaced = text.replacingOccurrences(
            of: #"([a-z0-9])([A-Z])"#,
            with: "$1 $2",
            options: .regularExpression
        )
        return spaced
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
    }
}

// MARK: - TBX-P2-06: Image EXIF / GPS Inspector & Privacy Scrubber

public struct ToolboxMetadataEntry: Identifiable, Equatable, Sendable {
    public let id: String
    public let group: String
    public let key: String
    public let value: String
    public let isPrivacySensitive: Bool
}

public struct ToolboxEXIFInspection: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let filename: String
    public let sourceURL: URL?
    public let sourceData: Data
    public let byteCount: Int
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let colorModel: String
    public let hasGPS: Bool
    public let gpsCoordinateText: String?
    public let cameraSummary: String?
    public let capturedAt: String?
    public let software: String?
    public let entries: [ToolboxMetadataEntry]

    public var sensitiveEntryCount: Int {
        entries.filter(\.isPrivacySensitive).count
    }
}

public struct ToolboxEXIFScrubResult: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let sourceFilename: String
    public let outputFilename: String
    public let outputData: Data
    public let originalByteCount: Int
    public let outputByteCount: Int
    public let removedEntryCount: Int
    public let gpsRemoved: Bool
    public let pixelWidth: Int
    public let pixelHeight: Int
}

public enum ToolboxEXIFError: LocalizedError, Equatable, Sendable {
    case unreadableImage
    case encodingFailed

    public var errorDescription: String? {
        switch self {
        case .unreadableImage: "Unable to decode image file."
        case .encodingFailed: "Failed to encode scrubbed image."
        }
    }
}

public enum ToolboxEXIFService {
    public static func inspect(fileURL: URL) throws -> ToolboxEXIFInspection {
        let data = try Data(contentsOf: fileURL)
        return inspect(data: data, filename: fileURL.lastPathComponent, sourceURL: fileURL)
    }

    public static func inspect(
        data: Data,
        filename: String,
        sourceURL: URL? = nil
    ) -> ToolboxEXIFInspection {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let rawProps = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any] else {
            return ToolboxEXIFInspection(
                id: UUID(),
                filename: filename,
                sourceURL: sourceURL,
                sourceData: data,
                byteCount: data.count,
                pixelWidth: 0,
                pixelHeight: 0,
                colorModel: "Unknown",
                hasGPS: false,
                gpsCoordinateText: nil,
                cameraSummary: nil,
                capturedAt: nil,
                software: nil,
                entries: []
            )
        }

        let width = (rawProps[kCGImagePropertyPixelWidth as String] as? Int) ?? 0
        let height = (rawProps[kCGImagePropertyPixelHeight as String] as? Int) ?? 0
        let colorModel = (rawProps[kCGImagePropertyColorModel as String] as? String) ?? "RGB"

        let gpsDict = rawProps[kCGImagePropertyGPSDictionary as String] as? [String: Any]
        let exifDict = rawProps[kCGImagePropertyExifDictionary as String] as? [String: Any]
        let tiffDict = rawProps[kCGImagePropertyTIFFDictionary as String] as? [String: Any]
        let iptcDict = rawProps[kCGImagePropertyIPTCDictionary as String] as? [String: Any]
        let pngDict = rawProps[kCGImagePropertyPNGDictionary as String] as? [String: Any]

        var gpsText: String?
        if let gpsDict,
           let lat = (gpsDict[kCGImagePropertyGPSLatitude as String] as? NSNumber)?.doubleValue,
           let lon = (gpsDict[kCGImagePropertyGPSLongitude as String] as? NSNumber)?.doubleValue {
            let latRef = (gpsDict[kCGImagePropertyGPSLatitudeRef as String] as? String) ?? "N"
            let lonRef = (gpsDict[kCGImagePropertyGPSLongitudeRef as String] as? String) ?? "E"
            let signedLat = latRef.uppercased() == "S" ? -abs(lat) : abs(lat)
            let signedLon = lonRef.uppercased() == "W" ? -abs(lon) : abs(lon)
            if let alt = (gpsDict[kCGImagePropertyGPSAltitude as String] as? NSNumber)?.doubleValue {
                gpsText = String(format: "%.5f, %.5f (%.0fm)", signedLat, signedLon, alt)
            } else {
                gpsText = String(format: "%.5f, %.5f", signedLat, signedLon)
            }
        }
        let hasGPS = (gpsDict != nil && !(gpsDict?.isEmpty ?? true))

        let make = (tiffDict?[kCGImagePropertyTIFFMake as String] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let model = (tiffDict?[kCGImagePropertyTIFFModel as String] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let lens = (exifDict?[kCGImagePropertyExifLensModel as String] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let cameraParts = [make, model, lens].compactMap { part -> String? in
            guard let part, !part.isEmpty else { return nil }
            return part
        }
        let cameraSummary = cameraParts.isEmpty ? nil : cameraParts.joined(separator: " · ")

        let capturedAt = (exifDict?[kCGImagePropertyExifDateTimeOriginal as String] as? String)
            ?? (tiffDict?[kCGImagePropertyTIFFDateTime as String] as? String)
        let software = tiffDict?[kCGImagePropertyTIFFSoftware as String] as? String

        var entries: [ToolboxMetadataEntry] = []
        let appendDict: (String, [String: Any]?, Bool) -> Void = { group, dict, sensitive in
            guard let dict else { return }
            for key in dict.keys.sorted() {
                guard let val = dict[key] else { continue }
                let formatted = formatMetadataValue(val)
                guard !formatted.isEmpty else { continue }
                entries.append(ToolboxMetadataEntry(
                    id: "\(group).\(key)",
                    group: group,
                    key: key,
                    value: formatted,
                    isPrivacySensitive: sensitive
                ))
            }
        }

        appendDict("GPS", gpsDict, true)
        appendDict("EXIF", exifDict, true)
        appendDict("TIFF", tiffDict, true)
        appendDict("IPTC", iptcDict, true)
        appendDict("PNG", pngDict, false)

        return ToolboxEXIFInspection(
            id: UUID(),
            filename: filename,
            sourceURL: sourceURL,
            sourceData: data,
            byteCount: data.count,
            pixelWidth: width,
            pixelHeight: height,
            colorModel: colorModel,
            hasGPS: hasGPS,
            gpsCoordinateText: gpsText,
            cameraSummary: cameraSummary,
            capturedAt: capturedAt,
            software: software,
            entries: entries
        )
    }

    /// Re-encodes pixel bitmap with all EXIF / GPS / TIFF / IPTC / MakerNote metadata stripped
    /// while normalizing EXIF orientation so rotated photos remain upright.
    public static func scrub(
        inspection: ToolboxEXIFInspection,
        preferredFormat: ImageOutputFormat? = nil
    ) throws -> ToolboxEXIFScrubResult {
        guard let source = CGImageSourceCreateWithData(inspection.sourceData as CFData, nil) else {
            throw ToolboxEXIFError.unreadableImage
        }

        let props = (CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any]) ?? [:]
        let orientationRaw = (props[kCGImagePropertyOrientation as String] as? UInt32) ?? 1

        guard let rawCG = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw ToolboxEXIFError.unreadableImage
        }
        let uprightCG = normalizeOrientation(rawCG, exifOrientation: orientationRaw)

        let ext = (inspection.filename as NSString).pathExtension.lowercased()
        let format: ImageOutputFormat = preferredFormat ?? {
            switch ext {
            case "jpg", "jpeg": .jpeg
            case "heic", "heif": .heic
            case "tif", "tiff": .tiff
            default: .png
            }
        }()

        let outData = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            outData as CFMutableData,
            format.utType.identifier as CFString,
            1,
            nil
        ) else {
            throw ToolboxEXIFError.encodingFailed
        }

        var encodeOptions: [CFString: Any] = [
            kCGImagePropertyOrientation: 1
        ]
        if format.supportsLossyQuality {
            encodeOptions[kCGImageDestinationLossyCompressionQuality] = 0.92
        }

        CGImageDestinationAddImage(destination, uprightCG, encodeOptions as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            throw ToolboxEXIFError.encodingFailed
        }

        let cleanData = outData as Data
        let afterInspection = inspect(data: cleanData, filename: inspection.filename)
        let removedCount = max(0, inspection.sensitiveEntryCount - afterInspection.sensitiveEntryCount)
        let stem = (inspection.filename as NSString).deletingPathExtension
        let outName = "\(stem)-clean.\(format.fileExtension)"

        return ToolboxEXIFScrubResult(
            id: UUID(),
            sourceFilename: inspection.filename,
            outputFilename: outName,
            outputData: cleanData,
            originalByteCount: inspection.byteCount,
            outputByteCount: cleanData.count,
            removedEntryCount: removedCount,
            gpsRemoved: inspection.hasGPS && !afterInspection.hasGPS,
            pixelWidth: uprightCG.width,
            pixelHeight: uprightCG.height
        )
    }

    private static func normalizeOrientation(_ image: CGImage, exifOrientation: UInt32) -> CGImage {
        guard exifOrientation != 1, (2...8).contains(exifOrientation) else { return image }
        let w = image.width
        let h = image.height
        let swapDims = [5, 6, 7, 8].contains(exifOrientation)
        let dstW = swapDims ? h : w
        let dstH = swapDims ? w : h

        let colorSpace = image.colorSpace ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: dstW,
            height: dstH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return image
        }

        let wF = CGFloat(w)
        let hF = CGFloat(h)
        let transform: CGAffineTransform
        switch exifOrientation {
        case 2:
            transform = CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: wF, ty: 0)
        case 3:
            transform = CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: wF, ty: hF)
        case 4:
            transform = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: hF)
        case 5:
            transform = CGAffineTransform(a: 0, b: -1, c: -1, d: 0, tx: hF, ty: wF)
        case 6:
            transform = CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: wF)
        case 7:
            transform = CGAffineTransform(a: 0, b: 1, c: 1, d: 0, tx: 0, ty: 0)
        case 8:
            transform = CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: hF, ty: 0)
        default:
            transform = .identity
        }

        ctx.concatenate(transform)
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage() ?? image
    }

    private static func formatMetadataValue(_ raw: Any) -> String {
        if let str = raw as? String {
            return str.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let num = raw as? NSNumber {
            return num.stringValue
        }
        if let arr = raw as? [Any] {
            return arr.prefix(8).map { formatMetadataValue($0) }.joined(separator: ", ")
        }
        return String(describing: raw)
    }
}
