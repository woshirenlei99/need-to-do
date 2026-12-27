import XCTest
@testable import DayFlow

final class CalendarAndFormatTests: XCTestCase {
    private func makeCalendar() -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "zh_CN")
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        calendar.firstWeekday = 2
        calendar.minimumDaysInFirstWeek = 4
        return calendar
    }

    func testWeekAndMonthStartsFollowMondayFirstPlannerCalendar() {
        let calendar = makeCalendar()
        let thursday = calendar.date(from: DateComponents(year: 2026, month: 12, day: 24, hour: 19))!
        let weekStart = calendar.weekStart(for: thursday)
        XCTAssertEqual(calendar.component(.day, from: weekStart), 21)
        XCTAssertEqual(calendar.component(.weekday, from: weekStart), 2)
        XCTAssertEqual(calendar.component(.hour, from: weekStart), 0)

        let monthStart = calendar.monthStart(for: thursday)
        XCTAssertEqual(calendar.component(.year, from: monthStart), 2026)
        XCTAssertEqual(calendar.component(.month, from: monthStart), 12)
        XCTAssertEqual(calendar.component(.day, from: monthStart), 1)

        let nextMonth = calendar.month(after: monthStart, by: 1)
        XCTAssertEqual(calendar.component(.year, from: nextMonth), 2027)
        XCTAssertEqual(calendar.component(.month, from: nextMonth), 1)
        XCTAssertEqual(calendar.component(.day, from: nextMonth), 1)
    }

    func testISODayRoundTripAndRejectsInvalidDates() {
        let calendar = makeCalendar()
        let date = calendar.date(from: DateComponents(year: 2026, month: 12, day: 24, hour: 23))!
        XCTAssertEqual(PlannerFormat.isoDay(from: date, calendar: calendar), "2026-12-24")
        XCTAssertEqual(
            PlannerFormat.parseISODay("2026-12-24", calendar: calendar),
            calendar.startOfDay(for: date)
        )
        XCTAssertNil(PlannerFormat.parseISODay("2026-02-31", calendar: calendar))
        XCTAssertNil(PlannerFormat.parseISODay("2026-13-01", calendar: calendar))
        XCTAssertNil(PlannerFormat.parseISODay("明天", calendar: calendar))
    }

    func testHourFormattingAndWeekLabels() {
        let calendar = makeCalendar()
        XCTAssertEqual(PlannerFormat.hourLabel(0), "00:00")
        XCTAssertEqual(PlannerFormat.hourLabel(24), "24:00")
        XCTAssertEqual(PlannerFormat.hourRange(9, 11), "09:00–11:00")

        let thursday = calendar.date(from: DateComponents(year: 2026, month: 12, day: 24))!
        XCTAssertEqual(PlannerFormat.weekdayShort(thursday, calendar: calendar), "周四")
        XCTAssertEqual(PlannerFormat.weekdayNarrow(thursday, calendar: calendar), "四")
        XCTAssertEqual(PlannerFormat.fullDay(thursday, calendar: calendar), "12月24日 周四")
        XCTAssertEqual(PlannerFormat.monthTitle(thursday, calendar: calendar), "2026年12月")
    }

    func testTagCodecIgnoresMalformedEntriesAndRoundTrips() {
        let a = UUID(uuidString: "11111111-1111-4111-8111-111111111111")!
        let b = UUID(uuidString: "AAAAAAAA-BBBB-4CCC-8DDD-EEEEEEEEEEEE")!
        let encoded = TagCodec.encode([b, a, b])
        let decoded = TagCodec.decode("\(encoded), nope, \(a.uuidString)")
        XCTAssertEqual(decoded, Set([a, b]))
        XCTAssertTrue(TagCodec.decode("").isEmpty)
        XCTAssertTrue(TagCodec.decode("bad, also-bad").isEmpty)

        let catalog = TagCatalog.all(custom: [])
        XCTAssertEqual(Set(TagCatalog.builtIns.map(\.id)).count, TagCatalog.builtIns.count)
        XCTAssertEqual(Set(TagCatalog.builtIns.map(\.colorHex)).count, TagCatalog.builtIns.count)
        XCTAssertEqual(TagCatalog.match(name: " 工作 ", in: catalog)?.id, TagCatalog.builtIns[0].id)
        XCTAssertEqual(TagCatalog.resolve(names: ["工作", "不存在", "工作"], in: catalog), [TagCatalog.builtIns[0].id])
    }
}
