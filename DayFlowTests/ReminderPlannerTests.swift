import XCTest
@testable import DayFlow

final class ReminderPlannerTests: XCTestCase {
    private func makeCalendar() -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "zh_CN")
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        calendar.firstWeekday = 2
        return calendar
    }

    private func date(
        _ year: Int,
        _ month: Int,
        _ day: Int,
        _ hour: Int = 0,
        _ minute: Int = 0,
        calendar: Calendar
    ) -> Date {
        calendar.date(from: DateComponents(
            year: year, month: month, day: day, hour: hour, minute: minute
        ))!
    }

    private func scheduled(
        id: UUID = UUID(),
        title: String = "评审",
        day: Date,
        start: Int = 9,
        end: Int = 10,
        priority: Int = 4,
        completed: Bool = false,
        enabled: Bool = true,
        lead: Int = 5
    ) -> ScheduledReminderSpec {
        ScheduledReminderSpec(
            id: id, title: title, day: day, startHour: start, endHour: end,
            priority: priority, isCompleted: completed, reminderEnabled: enabled,
            leadMinutes: lead
        )
    }

    private func permanent(
        id: UUID = UUID(),
        title: String = "吃药",
        start: Int? = 8,
        end: Int? = 9,
        enabled: Bool = true,
        lead: Int = 5,
        lastCompletedDay: Date? = nil
    ) -> PermanentReminderSpec {
        PermanentReminderSpec(
            id: id, title: title, priority: 3, startHour: start, endHour: end,
            reminderEnabled: enabled, leadMinutes: lead,
            lastCompletedDay: lastCompletedDay
        )
    }

    func testScheduledReminderUsesDefaultFiveMinutesAndBuildsExpectedPlan() {
        let calendar = makeCalendar()
        let day = date(2026, 12, 24, calendar: calendar)
        let now = date(2026, 12, 24, 8, 0, calendar: calendar)
        let id = UUID()
        let plans = ReminderPlanner.plan(
            scheduled: [scheduled(id: id, day: day)],
            permanent: [],
            now: now,
            calendar: calendar
        )

        XCTAssertEqual(plans.count, 1)
        XCTAssertEqual(plans[0].identifier, "task-\(id.uuidString)")
        XCTAssertEqual(plans[0].title, "评审")
        XCTAssertEqual(plans[0].kind, "scheduled")
        XCTAssertEqual(plans[0].body, "09:00–10:00 · 优先级 4")
        XCTAssertEqual(plans[0].triggerDate, date(2026, 12, 24, 8, 55, calendar: calendar))
    }

    func testReminderLeadCanBeZeroOrFreeFormAndPastTriggersAreSkipped() {
        let calendar = makeCalendar()
        let day = date(2026, 12, 24, calendar: calendar)
        let now = date(2026, 12, 24, 8, 56, calendar: calendar)
        let zeroLead = ReminderPlanner.plan(
            scheduled: [scheduled(day: day, lead: 0)],
            permanent: [],
            now: now,
            calendar: calendar
        )
        XCTAssertEqual(zeroLead.first?.triggerDate, date(2026, 12, 24, 9, 0, calendar: calendar))

        let tooLate = ReminderPlanner.plan(
            scheduled: [scheduled(day: day, lead: 5)],
            permanent: [],
            now: now,
            calendar: calendar
        )
        XCTAssertTrue(tooLate.isEmpty)

        let longLead = ReminderPlanner.plan(
            scheduled: [scheduled(day: day, start: 12, end: 13, lead: 180)],
            permanent: [],
            now: now,
            calendar: calendar
        )
        XCTAssertEqual(longLead.first?.triggerDate, date(2026, 12, 24, 9, 0, calendar: calendar))
    }

    func testCompletedDisabledAndTimelessTasksDoNotProduceReminders() {
        let calendar = makeCalendar()
        let day = date(2026, 12, 24, calendar: calendar)
        let now = date(2026, 12, 24, 7, 0, calendar: calendar)
        let plans = ReminderPlanner.plan(
            scheduled: [
                scheduled(day: day, completed: true),
                scheduled(day: day, enabled: false)
            ],
            permanent: [
                permanent(start: nil, end: nil),
                permanent(start: 9, end: 9),
                permanent(enabled: false)
            ],
            now: now,
            calendar: calendar
        )
        XCTAssertTrue(plans.isEmpty)
    }

    func testTimedPermanentTaskGetsRollingOneShotBatchAndSkipsCompletedDay() {
        let calendar = makeCalendar()
        let today = date(2026, 12, 24, calendar: calendar)
        let now = date(2026, 12, 24, 7, 0, calendar: calendar)
        let id = UUID()
        let completedToday = permanent(id: id, lastCompletedDay: today)
        let plans = ReminderPlanner.plan(
            scheduled: [],
            permanent: [completedToday],
            now: now,
            calendar: calendar
        )

        XCTAssertEqual(plans.count, SettingsKeys.permanentReminderHorizonDays - 1)
        XCTAssertFalse(plans.contains { $0.identifier.contains("20261224") })
        XCTAssertTrue(plans.first?.identifier.hasPrefix("permanent-\(id.uuidString)-20261225-08") == true)
        XCTAssertEqual(plans.first?.triggerDate, date(2026, 12, 25, 7, 55, calendar: calendar))
        XCTAssertTrue(plans.allSatisfy { $0.kind == "permanent" && $0.title == "吃药" })
        XCTAssertTrue(plans.allSatisfy { $0.identifier.hasPrefix("permanent-\(id.uuidString)-") })
        XCTAssertEqual(Set(plans.map(\.identifier)).count, plans.count)
    }

    func testPermanentReminderWindowShiftsWhenTodaysTriggerHasPassed() {
        let calendar = makeCalendar()
        let now = date(2026, 12, 24, 8, 0, calendar: calendar)
        let plans = ReminderPlanner.plan(
            scheduled: [],
            permanent: [permanent(start: 8, end: 9, lead: 5)],
            now: now,
            calendar: calendar
        )
        XCTAssertEqual(plans.count, SettingsKeys.permanentReminderHorizonDays - 1)
        XCTAssertFalse(plans.contains { $0.identifier.contains("20261224") })
        XCTAssertEqual(plans.first?.triggerDate, date(2026, 12, 25, 7, 55, calendar: calendar))
    }

    func testReminderIdentifiersManagedPrefixesAndStablePermanentFormat() {
        let calendar = makeCalendar()
        let id = UUID(uuidString: "AAAAAAAA-BBBB-4CCC-8DDD-EEEEEEEEEEEE")!
        let day = date(2026, 12, 24, calendar: calendar)
        XCTAssertTrue(ReminderPlanner.isManagedIdentifier("task-abc"))
        XCTAssertTrue(ReminderPlanner.isManagedIdentifier("permanent-abc"))
        XCTAssertFalse(ReminderPlanner.isManagedIdentifier("other-abc"))
        XCTAssertEqual(
            ReminderPlanner.permanentIdentifier(taskID: id, day: day, startHour: 8, calendar: calendar),
            "permanent-AAAAAAAA-BBBB-4CCC-8DDD-EEEEEEEEEEEE-20261224-08"
        )
        XCTAssertEqual(ReminderPlanner.triggerDate(day: day, startHour: 0, leadMinutes: 5, calendar: calendar),
                       date(2026, 12, 23, 23, 55, calendar: calendar),
                       "A midnight task reminder can land on the previous day")
    }
}
