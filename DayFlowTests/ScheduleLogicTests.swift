import XCTest
@testable import DayFlow

final class ScheduleLogicTests: XCTestCase {
    private func makeCalendar() -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "zh_CN")
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        calendar.firstWeekday = 2
        calendar.minimumDaysInFirstWeek = 4
        return calendar
    }

    private func date(
        _ year: Int,
        _ month: Int,
        _ day: Int,
        hour: Int = 0,
        calendar: Calendar
    ) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    private func entry(
        id: UUID = UUID(),
        title: String = "任务",
        date: Date,
        start: Int = 9,
        end: Int = 10,
        priority: Int = 3,
        sortOrder: Double = 0,
        createdOrder: Double = 0,
        completed: Bool = false,
        permanent: Bool = false
    ) -> ScheduleEntry {
        ScheduleEntry(
            id: id,
            title: title,
            date: date,
            startHour: start,
            endHour: end,
            priority: priority,
            sortOrder: sortOrder,
            createdAt: Date(timeIntervalSince1970: createdOrder),
            isCompleted: completed,
            isPermanent: permanent
        )
    }

    func testTimelineMergesOverlapsInsideSamePriorityColumn() {
        let calendar = makeCalendar()
        let day = date(2026, 12, 24, calendar: calendar)
        let firstID = UUID()
        let secondID = UUID()
        let thirdID = UUID()

        let blocks = TimelineBuilder.blocks(from: [
            entry(id: firstID, title: "B", date: day, start: 9, end: 11, priority: 3, sortOrder: 20),
            entry(id: secondID, title: "A", date: day, start: 10, end: 12, priority: 3, sortOrder: 10),
            entry(id: thirdID, title: "C", date: day, start: 12, end: 13, priority: 3, sortOrder: 0)
        ])

        XCTAssertEqual(blocks.count, 2)
        XCTAssertEqual(blocks[0].startHour, 9)
        XCTAssertEqual(blocks[0].endHour, 12)
        XCTAssertEqual(blocks[0].titles, ["A", "B"], "Entries follow manual order, not insertion order")
        XCTAssertEqual(blocks[0].priority, 3)
        XCTAssertEqual(blocks[1].titles, ["C"], "Touching intervals must not be merged")
        XCTAssertEqual(blocks[1].startHour, 12)
    }

    func testTimelineKeepsDifferentPrioritiesInSeparateColumns() {
        let calendar = makeCalendar()
        let day = date(2026, 12, 24, calendar: calendar)
        let blocks = TimelineBuilder.blocks(from: [
            entry(title: "低", date: day, start: 9, end: 11, priority: 2),
            entry(title: "高", date: day, start: 9, end: 11, priority: 5),
            entry(title: "完成", date: day, start: 9, end: 11, priority: 4, completed: true)
        ])

        XCTAssertEqual(blocks.map(\.priority), [5, 2])
        XCTAssertEqual(blocks.map(\.titles), [["高"], ["低"]])
    }

    func testTimelineChainsTransitiveOverlapsAndExcludesInvalidEntries() {
        let calendar = makeCalendar()
        let day = date(2026, 12, 24, calendar: calendar)
        let blocks = TimelineBuilder.blocks(from: [
            entry(title: "一", date: day, start: 9, end: 11, priority: 4, sortOrder: 0),
            entry(title: "二", date: day, start: 10, end: 12, priority: 4, sortOrder: 10),
            entry(title: "三", date: day, start: 11, end: 13, priority: 4, sortOrder: 20),
            entry(title: "无效", date: day, start: 14, end: 14, priority: 4)
        ])

        XCTAssertEqual(blocks.count, 1)
        XCTAssertEqual(blocks[0].startHour, 9)
        XCTAssertEqual(blocks[0].endHour, 13)
        XCTAssertEqual(blocks[0].titles, ["一", "二", "三"])
    }

    func testTimelineTieBreaksScheduledBeforePermanent() {
        let calendar = makeCalendar()
        let day = date(2026, 12, 24, calendar: calendar)
        let blocks = TimelineBuilder.blocks(from: [
            entry(title: "常驻", date: day, start: 9, end: 10, priority: 3, sortOrder: 0, permanent: true),
            entry(title: "定时", date: day, start: 9, end: 10, priority: 3, sortOrder: 0, permanent: false)
        ])

        XCTAssertEqual(blocks.first?.titles, ["定时", "常驻"])
    }

    func testWeekBuilderUsesMondayFirstAndSevenDays() {
        let calendar = makeCalendar()
        let thursday = date(2026, 12, 24, calendar: calendar)
        let days = WeekBuilder.weekDates(containing: thursday, calendar: calendar)

        XCTAssertEqual(days.count, 7)
        XCTAssertEqual(calendar.component(.day, from: days[0]), 21)
        XCTAssertEqual(calendar.component(.weekday, from: days[0]), 2)
        XCTAssertEqual(calendar.component(.day, from: days[6]), 27)
    }

    func testWeekBuilderPacksOverlappingTasksIntoLanes() {
        let calendar = makeCalendar()
        let weekStart = date(2026, 12, 21, calendar: calendar)
        let monday = weekStart
        let tuesday = date(2026, 12, 22, calendar: calendar)
        let nextWeek = date(2026, 12, 28, calendar: calendar)

        let blocks = WeekBuilder.blocks(
            forWeekStarting: weekStart,
            entries: [
                entry(title: "重叠A", date: monday, start: 9, end: 11, priority: 5, sortOrder: 0),
                entry(title: "重叠B", date: monday, start: 10, end: 12, priority: 4, sortOrder: 1),
                entry(title: "之后", date: monday, start: 12, end: 13, priority: 3, sortOrder: 2),
                entry(title: "周二", date: tuesday, start: 8, end: 9, priority: 2),
                entry(title: "下一周", date: nextWeek, start: 8, end: 9, priority: 1),
                entry(title: "完成", date: monday, start: 15, end: 16, priority: 5, completed: true)
            ],
            calendar: calendar
        )

        let mondayBlocks = blocks.filter { $0.dayIndex == 0 }
        XCTAssertEqual(mondayBlocks.count, 3)
        XCTAssertEqual(mondayBlocks.filter { $0.title == "重叠A" }.first?.laneCount, 2)
        XCTAssertEqual(mondayBlocks.filter { $0.title == "重叠B" }.first?.laneCount, 2)
        XCTAssertEqual(mondayBlocks.first { $0.title == "重叠A" }?.laneIndex, 0)
        XCTAssertEqual(mondayBlocks.first { $0.title == "重叠B" }?.laneIndex, 1)
        XCTAssertEqual(mondayBlocks.first { $0.title == "之后" }?.laneCount, 1)
        XCTAssertEqual(blocks.filter { $0.dayIndex == 1 }.map(\.title), ["周二"])
        XCTAssertFalse(blocks.contains { $0.title == "下一周" || $0.title == "完成" })
        XCTAssertTrue(blocks.allSatisfy { $0.dayIndex >= 0 && $0.dayIndex < 7 })
    }

    func testMonthCountsIncludeCompletedAndPermanentTasks() {
        let calendar = makeCalendar()
        let december = date(2026, 12, 1, calendar: calendar)
        let dec24 = date(2026, 12, 24, calendar: calendar)
        let dec31 = date(2026, 12, 31, calendar: calendar)
        let january = date(2027, 1, 2, calendar: calendar)
        let entries = [
            entry(date: dec24, completed: false),
            entry(date: dec24, completed: true),
            entry(date: dec31, completed: true),
            entry(date: january, completed: false)
        ]

        let counts = MonthCounts.counts(
            forMonthContaining: december,
            scheduledEntries: entries,
            permanentCount: 2,
            calendar: calendar
        )

        XCTAssertEqual(counts.count, 31)
        XCTAssertEqual(counts[dec24], 4)
        XCTAssertEqual(counts[dec31], 3)
        XCTAssertEqual(counts[date(2026, 12, 1, calendar: calendar)], 2)
        XCTAssertNil(counts[calendar.dayStart(for: january)])
        XCTAssertEqual(counts.values.reduce(0, +), 31 * 2 + 3)
    }

    func testRecurrenceMovesForwardFromCadenceAndSkipsOverdueDates() {
        let calendar = makeCalendar()
        let dec24 = date(2026, 12, 24, calendar: calendar)

        let daily = RecurrenceEngine.nextOccurrenceDate(
            after: dec24, everyDays: 1, notBeforeOrOn: dec24,
            endDate: nil, calendar: calendar
        )
        XCTAssertEqual(daily, date(2026, 12, 25, calendar: calendar))

        let weekly = RecurrenceEngine.nextOccurrenceDate(
            after: dec24, everyDays: 7, notBeforeOrOn: dec24,
            endDate: date(2026, 12, 30, calendar: calendar), calendar: calendar
        )
        XCTAssertNil(weekly)
        let weeklyInclusive = RecurrenceEngine.nextOccurrenceDate(
            after: dec24, everyDays: 7, notBeforeOrOn: dec24,
            endDate: date(2026, 12, 31, calendar: calendar), calendar: calendar
        )
        XCTAssertEqual(weeklyInclusive, date(2026, 12, 31, calendar: calendar))

        // A daily task from five days ago is completed today: the next copy
        // must not reappear today, so cadence advances to tomorrow.
        let overdueDaily = RecurrenceEngine.nextOccurrenceDate(
            after: date(2026, 12, 19, calendar: calendar),
            everyDays: 1,
            notBeforeOrOn: dec24,
            endDate: nil,
            calendar: calendar
        )
        XCTAssertEqual(overdueDaily, date(2026, 12, 25, calendar: calendar))

        let futureWeekly = RecurrenceEngine.nextOccurrenceDate(
            after: date(2026, 12, 31, calendar: calendar),
            everyDays: 7,
            notBeforeOrOn: dec24,
            endDate: nil,
            calendar: calendar
        )
        XCTAssertEqual(futureWeekly, date(2027, 1, 7, calendar: calendar))
    }

    func testRecurrenceSupportsHalfMonthFifteenDaysAndRejectsUnknownIntervals() {
        let calendar = makeCalendar()
        let next = RecurrenceEngine.nextOccurrenceDate(
            after: date(2026, 12, 20, calendar: calendar),
            everyDays: 15,
            notBeforeOrOn: date(2026, 12, 20, calendar: calendar),
            endDate: nil,
            calendar: calendar
        )
        XCTAssertEqual(next, date(2027, 1, 4, calendar: calendar))

        XCTAssertNil(
            RecurrenceEngine.nextOccurrenceDate(
                after: date(2026, 12, 20, calendar: calendar),
                everyDays: 3,
                notBeforeOrOn: date(2026, 12, 20, calendar: calendar),
                endDate: nil,
                calendar: calendar
            )
        )
    }

    func testRecurrenceRespectsEndDateAfterSkippingOverdueOccurrences() {
        let calendar = makeCalendar()
        let anchor = date(2026, 12, 1, calendar: calendar)
        let today = date(2026, 12, 24, calendar: calendar)

        XCTAssertEqual(
            RecurrenceEngine.nextOccurrenceDate(
                after: anchor, everyDays: 7, notBeforeOrOn: today,
                endDate: date(2026, 12, 28, calendar: calendar), calendar: calendar
            ),
            nil
        )
        XCTAssertEqual(
            RecurrenceEngine.nextOccurrenceDate(
                after: anchor, everyDays: 7, notBeforeOrOn: today,
                endDate: date(2026, 12, 29, calendar: calendar), calendar: calendar
            ),
            date(2026, 12, 29, calendar: calendar)
        )
    }
}
