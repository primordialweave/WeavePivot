import Foundation

/// Pure-Foundation calendar grid and Chinese lunar almanac helper for 月令 (`CalendarPlugin`).
/// Uses only `Foundation.Calendar(identifier: .chinese)` and the active Gregorian calendar (`BKD-01`).
public enum CalendarAlmanac {
    private static let heavenlyStems = ["甲", "乙", "丙", "丁", "戊", "己", "庚", "辛", "壬", "癸"]
    private static let earthlyBranches = ["子", "丑", "寅", "卯", "辰", "巳", "午", "未", "申", "酉", "戌", "亥"]
    private static let lunarMonths = ["正月", "二月", "三月", "四月", "五月", "六月", "七月", "八月", "九月", "十月", "冬月", "腊月"]
    private static let lunarDays = [
        "初一", "初二", "初三", "初四", "初五", "初六", "初七", "初八", "初九", "初十",
        "十一", "十二", "十三", "十四", "十五", "十六", "十七", "十八", "十九", "二十",
        "廿一", "廿二", "廿三", "廿四", "廿五", "廿六", "廿七", "廿八", "廿九", "三十"
    ]
    private static let chineseWeekdays = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"]
    private static let englishWeekdays = ["SUN", "MON", "TUE", "WED", "THU", "FRI", "SAT"]
    private static let englishMonthsShort = ["JAN", "FEB", "MAR", "APR", "MAY", "JUN", "JUL", "AUG", "SEP", "OCT", "NOV", "DEC"]
    private static let englishMonthsTitle = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

    /// Builds a Monday-first calendar instance preserving the supplied timezone/locale.
    public static func gregorianCalendar(from base: Calendar = .autoupdatingCurrent) -> Calendar {
        var cal = base
        cal.firstWeekday = 2 // Monday
        return cal
    }

    /// Formats a day key (`yyyy-MM-dd`) in the supplied calendar.
    public static func dayKey(for date: Date, calendar: Calendar = gregorianCalendar()) -> String {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        let y = comps.year ?? 1970
        let m = comps.month ?? 1
        let d = comps.day ?? 1
        return String(format: "%04d-%02d-%02d", y, m, d)
    }

    /// Parses a `yyyy-MM-dd` day key back to start-of-day in the supplied calendar.
    public static func date(fromDayKey key: String, calendar: Calendar = gregorianCalendar()) -> Date? {
        let parts = key.split(separator: "-")
        guard parts.count == 3,
              let year = Int(parts[0]),
              let month = Int(parts[1]),
              let day = Int(parts[2]),
              (1900...2200).contains(year),
              (1...12).contains(month),
              (1...31).contains(day) else {
            return nil
        }
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = day
        comps.hour = 0
        comps.minute = 0
        comps.second = 0
        guard let date = calendar.date(from: comps) else { return nil }
        // Reject rolled-over invalid dates like 2026-02-31
        let verified = calendar.dateComponents([.year, .month, .day], from: date)
        guard verified.year == year, verified.month == month, verified.day == day else {
            return nil
        }
        return calendar.startOfDay(for: date)
    }

    /// Returns the first day of the month containing `date`.
    public static func startOfMonth(for date: Date, calendar: Calendar = gregorianCalendar()) -> Date {
        let comps = calendar.dateComponents([.year, .month], from: date)
        return calendar.date(from: comps).map { calendar.startOfDay(for: $0) } ?? calendar.startOfDay(for: date)
    }

    /// Shifts a month anchor by `monthOffset` months.
    public static func shiftMonth(_ anchor: Date, by monthOffset: Int, calendar: Calendar = gregorianCalendar()) -> Date {
        let base = startOfMonth(for: anchor, calendar: calendar)
        return calendar.date(byAdding: .month, value: monthOffset, to: base).map { startOfMonth(for: $0, calendar: calendar) } ?? base
    }

    /// Computes a Monday-first month grid (35 cells when 5 weeks suffice, otherwise 42 cells).
    public static func monthGrid(
        containing anchor: Date,
        calendar: Calendar = gregorianCalendar()
    ) -> (gridStart: Date, gridEnd: Date, dayStarts: [Date], monthStart: Date) {
        let monthStart = startOfMonth(for: anchor, calendar: calendar)
        let weekday = calendar.component(.weekday, from: monthStart) // 1 = Sun, 2 = Mon, ... 7 = Sat
        let leadingOffset = (weekday + 5) % 7 // Mon -> 0, Tue -> 1, ..., Sun -> 6
        let daysInMonth = calendar.range(of: .day, in: .month, for: monthStart)?.count ?? 30
        let totalCells = (leadingOffset + daysInMonth) <= 35 ? 35 : 42

        let gridStart = calendar.date(byAdding: .day, value: -leadingOffset, to: monthStart) ?? monthStart
        var dayStarts: [Date] = []
        dayStarts.reserveCapacity(totalCells)
        for index in 0..<totalCells {
            if let day = calendar.date(byAdding: .day, value: index, to: gridStart) {
                dayStarts.append(calendar.startOfDay(for: day))
            }
        }
        let gridEnd = calendar.date(byAdding: .day, value: totalCells, to: gridStart) ?? gridStart
        return (gridStart, gridEnd, dayStarts, monthStart)
    }

    /// Short Chinese lunar day label (`初三`, or month name `冬月` / `闰四月` on day 1).
    public static func lunarDayShort(for date: Date, timeZone: TimeZone = .autoupdatingCurrent) -> String {
        var chinese = Calendar(identifier: .chinese)
        chinese.timeZone = timeZone
        let comps = chinese.dateComponents([.month, .day, .isLeapMonth], from: date)
        let day = comps.day ?? 1
        let month = comps.month ?? 1
        if day == 1 {
            let base = lunarMonths[max(0, min(lunarMonths.count - 1, month - 1))]
            return (comps.isLeapMonth == true) ? "闰\(base)" : base
        }
        return lunarDays[max(0, min(lunarDays.count - 1, day - 1))]
    }

    /// Full Chinese lunar almanac subtitle (`丙午年 · 冬月初三` or `冬月初三`).
    public static func lunarMonthDay(for date: Date, timeZone: TimeZone = .autoupdatingCurrent, includeGanZhiYear: Bool) -> String {
        var chinese = Calendar(identifier: .chinese)
        chinese.timeZone = timeZone
        let comps = chinese.dateComponents([.year, .month, .day, .isLeapMonth], from: date)
        let monthIdx = max(0, min(lunarMonths.count - 1, (comps.month ?? 1) - 1))
        let dayIdx = max(0, min(lunarDays.count - 1, (comps.day ?? 1) - 1))
        let monthPrefix = (comps.isLeapMonth == true) ? "闰" : ""
        let monthDay = "\(monthPrefix)\(lunarMonths[monthIdx])\(lunarDays[dayIdx])"
        guard includeGanZhiYear, let cycleYear = comps.year, cycleYear >= 1 else {
            return monthDay
        }
        let stem = heavenlyStems[(cycleYear - 1) % 10]
        let branch = earthlyBranches[(cycleYear - 1) % 12]
        return "\(stem)\(branch)年 · \(monthDay)"
    }

    public static func weekdayHeaders(isChinese: Bool) -> [String] {
        isChinese ? ["一", "二", "三", "四", "五", "六", "日"] : ["M", "T", "W", "T", "F", "S", "S"]
    }

    public static func weekdayLabel(for date: Date, calendar: Calendar = gregorianCalendar(), isChinese: Bool) -> String {
        let idx = max(0, min(6, calendar.component(.weekday, from: date) - 1))
        return isChinese ? chineseWeekdays[idx] : englishWeekdays[idx]
    }

    public static func monthShortLabel(for date: Date, calendar: Calendar = gregorianCalendar(), isChinese: Bool) -> String {
        let month = calendar.component(.month, from: date)
        if isChinese {
            return "\(month)月"
        }
        return englishMonthsShort[max(0, min(11, month - 1))]
    }

    public static func monthTitle(for date: Date, calendar: Calendar = gregorianCalendar(), isChinese: Bool, compact: Bool = false) -> String {
        let year = calendar.component(.year, from: date)
        let month = calendar.component(.month, from: date)
        if isChinese {
            return compact ? "\(month)月" : "\(year)年\(month)月"
        }
        let mName = englishMonthsTitle[max(0, min(11, month - 1))]
        return compact ? mName : "\(mName) \(year)"
    }

    public static func selectedDayTitle(
        for date: Date,
        today: Date,
        calendar: Calendar = gregorianCalendar(),
        isChinese: Bool,
        todayLabel: String
    ) -> String {
        let month = calendar.component(.month, from: date)
        let day = calendar.component(.day, from: date)
        let isToday = calendar.isDate(date, inSameDayAs: today)
        if isChinese {
            if isToday {
                return "\(todayLabel) · \(month)月\(day)日"
            }
            return "\(month)月\(day)日 \(weekdayLabel(for: date, calendar: calendar, isChinese: true))"
        }
        let mName = englishMonthsTitle[max(0, min(11, month - 1))]
        if isToday {
            return "\(todayLabel) · \(mName) \(day)"
        }
        let wd = englishWeekdays[max(0, min(6, calendar.component(.weekday, from: date) - 1))].capitalized
        return "\(wd), \(mName) \(day)"
    }

    public static func weekOfYearLabel(for date: Date, calendar: Calendar = gregorianCalendar(), isChinese: Bool) -> String {
        let week = calendar.component(.weekOfYear, from: date)
        return isChinese ? "第\(week)周" : "W\(week)"
    }

    public static func isWeekend(_ date: Date, calendar: Calendar = gregorianCalendar()) -> Bool {
        let weekday = calendar.component(.weekday, from: date)
        return weekday == 1 || weekday == 7
    }

    /// True if `event` occupies any portion of `[dayStart, dayEnd)`.
    public static func eventIntersectsDay(
        _ event: CalendarAgendaItem,
        dayStart: Date,
        dayEnd: Date
    ) -> Bool {
        if event.isAllDay {
            let effectiveEnd = event.endDate > event.startDate ? event.endDate : event.startDate.addingTimeInterval(1)
            return event.startDate < dayEnd && effectiveEnd > dayStart
        }
        let effectiveEnd = event.endDate > event.startDate ? event.endDate : event.startDate.addingTimeInterval(1)
        return event.startDate < dayEnd && effectiveEnd > dayStart
    }
}
