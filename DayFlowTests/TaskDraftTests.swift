import XCTest
@testable import DayFlow

final class TaskDraftTests: XCTestCase {
    private func makeCalendar() -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "zh_CN")
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        calendar.firstWeekday = 2
        return calendar
    }

    func testNormalizationTrimsAndClampsUserValues() {
        let calendar = makeCalendar()
        let start = calendar.date(from: DateComponents(year: 2026, month: 12, day: 24, hour: 14))!
        let tagA = UUID()
        let tagB = UUID()
        let raw = TaskDraft(
            kind: .scheduled,
            title: "  写周报  ",
            details: "  完成本周总结  ",
            date: start,
            startHour: 25,
            endHour: 4,
            hasTime: false,
            priority: 9,
            tagIDs: [tagA, tagB, tagA],
            isRecurring: false,
            recurrenceIntervalDays: 3,
            recurrenceEndDate: nil,
            reminderEnabled: true,
            reminderLeadMinutes: -50
        )
        let normalized = raw.normalized(calendar: calendar)

        XCTAssertTrue(normalized.isValid)
        XCTAssertEqual(normalized.title, "写周报")
        XCTAssertEqual(normalized.details, "完成本周总结")
        XCTAssertEqual(normalized.priority, 5)
        XCTAssertEqual(normalized.startHour, 23)
        XCTAssertEqual(normalized.endHour, 24)
        XCTAssertTrue(normalized.hasTime, "Scheduled tasks always have a time")
        XCTAssertEqual(normalized.reminderLeadMinutes, 0)
        XCTAssertEqual(normalized.tagIDs, [tagA, tagB])
        XCTAssertEqual(normalized.recurrenceIntervalDays, 1)
        XCTAssertNil(normalized.recurrenceEndDate)
    }

    func testRecurringDraftGetsFallbackEndDateAndKeepsEndDateOrdered() {
        let calendar = makeCalendar()
        let start = calendar.date(from: DateComponents(year: 2026, month: 12, day: 24, hour: 9))!
        let raw = TaskDraft(
            kind: .scheduled,
            title: "晨间复盘",
            date: start,
            startHour: 8,
            endHour: 9,
            priority: 4,
            isRecurring: true,
            recurrenceIntervalDays: 14,
            recurrenceEndDate: nil,
            reminderLeadMinutes: 10
        )
        let normalized = raw.normalized(calendar: calendar)

        XCTAssertEqual(normalized.recurrenceIntervalDays, 14)
        XCTAssertEqual(normalized.recurrenceEndDate, calendar.date(byAdding: .day, value: 30, to: calendar.startOfDay(for: start)))

        var earlierEnd = raw
        earlierEnd.recurrenceEndDate = calendar.date(byAdding: .day, value: -10, to: start)
        XCTAssertEqual(earlierEnd.normalized(calendar: calendar).recurrenceEndDate, calendar.startOfDay(for: start))
    }

    func testPermanentTaskDropsRecurrenceAndTimelessReminder() {
        let calendar = makeCalendar()
        let raw = TaskDraft(
            kind: .permanent,
            title: "喝水",
            hasTime: false,
            priority: 2,
            isRecurring: true,
            recurrenceIntervalDays: 1,
            recurrenceEndDate: Date(),
            reminderEnabled: true,
            reminderLeadMinutes: 5
        )
        let normalized = raw.normalized(calendar: calendar)

        XCTAssertEqual(normalized.kind, .permanent)
        XCTAssertFalse(normalized.hasTime)
        XCTAssertFalse(normalized.isRecurring)
        XCTAssertNil(normalized.recurrenceEndDate)
        XCTAssertFalse(normalized.reminderEnabled)
    }

    func testPermanentTaskCanHaveTimedReminder() {
        let normalized = TaskDraft.newPermanent(defaultLeadMinutes: 5)
        var draft = normalized
        draft.hasTime = true
        draft.startHour = 7
        draft.endHour = 8
        draft.reminderEnabled = true
        draft.reminderLeadMinutes = 15
        let result = draft.normalized(calendar: makeCalendar())

        XCTAssertTrue(result.hasTime)
        XCTAssertTrue(result.reminderEnabled)
        XCTAssertEqual(result.reminderLeadMinutes, 15)
        XCTAssertEqual(result.startHour, 7)
        XCTAssertEqual(result.endHour, 8)
    }

    func testEmptyOrWhitespaceTitleIsInvalidAndLeadIsCapped() {
        var draft = TaskDraft.newScheduled(date: Date(), priority: 3, startHour: 9)
        draft.title = " \n "
        draft.reminderLeadMinutes = 999_999
        let normalized = draft.normalized(calendar: makeCalendar())
        XCTAssertFalse(normalized.isValid)
        XCTAssertEqual(normalized.reminderLeadMinutes, 10080)
        XCTAssertFalse(TaskDraft.newPermanent().reminderEnabled)
        XCTAssertTrue(TaskDraft.newScheduled(date: Date()).reminderEnabled)
        XCTAssertEqual(TaskDraft.newScheduled(date: Date(), defaultLeadMinutes: 5).reminderLeadMinutes, 5)
    }

    func testNewScheduledFactoryClampsEndHourAndPriority() {
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let draft = TaskDraft.newScheduled(date: date, priority: 0, startHour: 23, endHour: 23)
        XCTAssertEqual(draft.priority, 1)
        XCTAssertEqual(draft.startHour, 23)
        XCTAssertEqual(draft.endHour, 24)
        XCTAssertEqual(draft.kind, .scheduled)
        XCTAssertTrue(draft.hasTime)
        XCTAssertEqual(draft.date, Calendar.planner.startOfDay(for: date))
    }
}
