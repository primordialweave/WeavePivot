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

