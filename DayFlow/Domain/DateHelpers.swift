import Foundation

extension Calendar {
    /// A Monday-first calendar that follows the device's current time zone.
    static var planner: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "zh_CN")
        calendar.timeZone = .autoupdatingCurrent
        calendar.firstWeekday = 2
        calendar.minimumDaysInFirstWeek = 4
        return calendar
    }

    func dayStart(for date: Date) -> Date {
        startOfDay(for: date)
    }

    func weekStart(for date: Date) -> Date {
        let interval = dateInterval(of: .weekOfYear, for: date)
        return dayStart(for: interval?.start ?? date)
    }

    func monthStart(for date: Date) -> Date {
        let interval = dateInterval(of: .month, for: date)
        return dayStart(for: interval?.start ?? date)
    }

    func day(after date: Date, by days: Int) -> Date {
        dayStart(for: self.date(byAdding: .day, value: days, to: date) ?? date)
    }

    func month(after date: Date, by months: Int) -> Date {
        let start = monthStart(for: date)
        let target = self.date(byAdding: .month, value: months, to: start) ?? start
        return monthStart(for: target)
    }

    func hourDate(on day: Date, hour: Int) -> Date {
        let start = dayStart(for: day)
        return self.date(byAdding: .hour, value: hour, to: start) ?? start
    }
}

enum PlannerFormat {
    private static let weekdayNames = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"]
    private static let weekdayNarrowNames = ["日", "一", "二", "三", "四", "五", "六"]

    static func weekdayShort(_ date: Date, calendar: Calendar = .planner) -> String {
        let index = calendar.component(.weekday, from: date) - 1
        guard weekdayNames.indices.contains(index) else { return "" }
        return weekdayNames[index]
    }

    static func weekdayNarrow(_ date: Date, calendar: Calendar = .planner) -> String {
        let index = calendar.component(.weekday, from: date) - 1
        guard weekdayNarrowNames.indices.contains(index) else { return "" }
        return weekdayNarrowNames[index]
    }

    static func hourLabel(_ hour: Int) -> String {
        String(format: "%02d:00", hour)
    }

    static func hourRange(_ startHour: Int, _ endHour: Int) -> String {
        "\(hourLabel(startHour))–\(hourLabel(endHour))"
    }

    static func timeLabel(_ date: Date, calendar: Calendar = .planner) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    static func dayNumber(_ date: Date, calendar: Calendar = .planner) -> String {
        "\(calendar.component(.day, from: date))"
    }

    static func monthDay(_ date: Date, calendar: Calendar = .planner) -> String {
        "\(calendar.component(.month, from: date))月\(calendar.component(.day, from: date))日"
    }

    static func monthTitle(_ date: Date, calendar: Calendar = .planner) -> String {
        "\(calendar.component(.year, from: date))年\(calendar.component(.month, from: date))月"
    }

    static func yearMonth(_ date: Date, calendar: Calendar = .planner) -> String {
        String(format: "%04d.%02d", calendar.component(.year, from: date), calendar.component(.month, from: date))
    }

    static func fullDay(_ date: Date, calendar: Calendar = .planner) -> String {
        "\(monthDay(date, calendar: calendar)) \(weekdayShort(date, calendar: calendar))"
    }

    static func weekRangeTitle(_ weekStart: Date, calendar: Calendar = .planner) -> String {
        let start = calendar.weekStart(for: weekStart)
        let end = calendar.day(after: start, by: 6)
        let startYear = calendar.component(.year, from: start)
        let endYear = calendar.component(.year, from: end)
        let startMonth = calendar.component(.month, from: start)
        let endMonth = calendar.component(.month, from: end)
        let startDay = calendar.component(.day, from: start)
        let endDay = calendar.component(.day, from: end)
        if startYear == endYear && startMonth == endMonth {
            return "\(startYear)年\(startMonth)月\(startDay)日 – \(endDay)日"
        }
        if startYear == endYear {
            return "\(startYear)年\(startMonth)月\(startDay)日 – \(endMonth)月\(endDay)日"
        }
        return "\(startYear)年\(startMonth)月\(startDay)日 – \(endYear)年\(endMonth)月\(endDay)日"
    }

    /// Stable, locale-independent day key used by prompts and diagnostics.
    static func isoDay(from date: Date, calendar: Calendar = .planner) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    static func parseISODay(_ string: String, calendar: Calendar = .planner) -> Date? {
        let parts = string.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        var components = DateComponents()
        components.year = parts[0]
        components.month = parts[1]
        components.day = parts[2]
        guard let date = calendar.date(from: components) else { return nil }
        let roundTrip = calendar.dateComponents([.year, .month, .day], from: date)
        guard roundTrip.year == parts[0], roundTrip.month == parts[1], roundTrip.day == parts[2] else {
            return nil
        }
        return calendar.dayStart(for: date)
    }
}

func plannerSameDay(_ lhs: Date, _ rhs: Date, calendar: Calendar = .planner) -> Bool {
    calendar.isDate(lhs, inSameDayAs: rhs)
}
