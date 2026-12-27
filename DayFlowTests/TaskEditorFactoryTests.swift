import Foundation
import XCTest
@testable import DayFlow

final class TaskEditorFactoryTests: XCTestCase {
    private func makeCalendar() -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "zh_CN")
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        calendar.firstWeekday = 2
        return calendar
    }

    private func day(
        _ year: Int,
        _ month: Int,
        _ day: Int,
        hour: Int = 0,
        minute: Int = 0,
        calendar: Calendar
    ) -> Date {
        calendar.date(from: DateComponents(
            year: year, month: month, day: day, hour: hour, minute: minute
        ))!
    }

    func testDefaultStartHourUsesNextWholeHourTodayAndNineOtherwise() {
        let calendar = makeCalendar()
        let today = day(2026, 12, 24, hour: 10, minute: 25, calendar: calendar)
        let morning = day(2026, 12, 24, hour: 6, minute: 10, calendar: calendar)
        let late = day(2026, 12, 24, hour: 23, minute: 40, calendar: calendar)
        let tomorrow = day(2026, 12, 25, calendar: calendar)

        XCTAssertEqual(
            TaskEditorDraftFactory.defaultStartHour(for: today, now: today, calendar: calendar),
            11
        )
        XCTAssertEqual(
            TaskEditorDraftFactory.defaultStartHour(for: today, now: morning, calendar: calendar),
            8
        )
        XCTAssertEqual(
            TaskEditorDraftFactory.defaultStartHour(for: today, now: late, calendar: calendar),
            23
        )
        XCTAssertEqual(
            TaskEditorDraftFactory.defaultStartHour(for: tomorrow, now: today, calendar: calendar),
            9
        )
    }

    func testNewScheduledDraftUsesDefaultLeadPriorityAndNextHourEnd() {
        let calendar = makeCalendar()
        let now = day(2026, 12, 24, hour: 10, minute: 25, calendar: calendar)
        let draft = TaskEditorDraftFactory.newScheduledDraft(
            date: now,
            priority: 9,
            now: now,
            calendar: calendar,
            defaultLeadMinutes: 15
        )

        XCTAssertEqual(draft.kind, .scheduled)
        XCTAssertEqual(draft.date, calendar.dayStart(for: now))
        XCTAssertTrue(draft.hasTime)
        XCTAssertEqual(draft.startHour, 11)
        XCTAssertEqual(draft.endHour, 12)
        XCTAssertEqual(draft.priority, 5)
        XCTAssertEqual(draft.reminderLeadMinutes, 15)
        XCTAssertTrue(draft.reminderEnabled)
        XCTAssertFalse(draft.isRecurring)
        XCTAssertEqual(draft.recurrenceIntervalDays, 1)
        XCTAssertNil(draft.recurrenceEndDate)
        XCTAssertFalse(draft.isValid, "A fresh draft has an empty title until the user types one")
    }

    func testNewPermanentDraftIsTimelessByDefault() {
        let calendar = makeCalendar()
        let selected = day(2026, 12, 24, calendar: calendar)
        let draft = TaskEditorDraftFactory.newPermanentDraft(
            referenceDate: selected,
            calendar: calendar,
            defaultLeadMinutes: 12
        )

        XCTAssertEqual(draft.kind, .permanent)
        XCTAssertEqual(draft.date, calendar.dayStart(for: selected))
        XCTAssertFalse(draft.hasTime)
        XCTAssertFalse(draft.reminderEnabled)
        XCTAssertFalse(draft.isRecurring)
        XCTAssertEqual(draft.priority, 3)
        XCTAssertEqual(draft.reminderLeadMinutes, 12)
        XCTAssertFalse(draft.isValid)
    }

    func testEditScheduledDraftRoundTripsEveryField() {
        let calendar = makeCalendar()
        let startDay = day(2026, 12, 24, calendar: calendar)
        let endDay = day(2027, 1, 24, calendar: calendar)
        let work = TagCatalog.builtIns[0].id
        let life = TagCatalog.builtIns[2].id

        let task = PlannerTask()
        let taskID = UUID()
        task.id = taskID
        task.title = " 写周报 "
        task.details = " 本周进展 "
        task.date = startDay
        task.startHour = 9
        task.endHour = 11
        task.priority = 4
        task.sortOrder = 23
        task.tagIDs = TagCodec.encode([life, work])
        task.isCompleted = false
        task.recurrenceIntervalDays = 7
        task.recurrenceEndDate = endDay
        task.reminderEnabled = true
        task.reminderLeadMinutes = 30
        task.createdAt = startDay
        task.updatedAt = startDay

        let draft = TaskEditorDraftFactory.editScheduledDraft(task, calendar: calendar)

        XCTAssertEqual(draft.id, taskID)
        XCTAssertEqual(draft.kind, .scheduled)
        XCTAssertEqual(draft.title, " 写周报 ")
        XCTAssertEqual(draft.details, " 本周进展 ")
        XCTAssertEqual(draft.date, startDay)
        XCTAssertEqual(draft.startHour, 9)
        XCTAssertEqual(draft.endHour, 11)
        XCTAssertEqual(draft.priority, 4)
        XCTAssertEqual(Set(draft.tagIDs), Set([work, life]))
        XCTAssertEqual(draft.tagIDs, draft.tagIDs.sorted { $0.uuidString < $1.uuidString })
        XCTAssertTrue(draft.isRecurring)
        XCTAssertEqual(draft.recurrenceIntervalDays, 7)
        XCTAssertEqual(draft.recurrenceEndDate, endDay)
        XCTAssertTrue(draft.hasTime)
        XCTAssertTrue(draft.reminderEnabled)
        XCTAssertEqual(draft.reminderLeadMinutes, 30)
    }

    func testEditScheduledDraftRepairsInvalidHoursAndRecurrenceInterval() {
        let calendar = makeCalendar()
        let startDay = day(2026, 12, 24, calendar: calendar)
        let task = PlannerTask()
        task.date = startDay
        task.title = "旧任务"
        task.startHour = 23
        task.endHour = 4
        task.priority = 0
        task.recurrenceIntervalDays = 9
        task.recurrenceEndDate = day(2026, 12, 1, calendar: calendar)
        task.reminderLeadMinutes = -20

        let draft = TaskEditorDraftFactory.editScheduledDraft(task, calendar: calendar)

        XCTAssertEqual(draft.startHour, 23)
        XCTAssertEqual(draft.endHour, 24)
        XCTAssertEqual(draft.priority, 1)
        XCTAssertEqual(draft.recurrenceIntervalDays, 1)
        XCTAssertEqual(draft.recurrenceEndDate, startDay, "End date earlier than start is clamped to the start")
        XCTAssertEqual(draft.reminderLeadMinutes, 0)
    }

    func testEditPermanentDraftRoundTripsTimedPermanentTask() {
        let calendar = makeCalendar()
        let selected = day(2026, 12, 24, calendar: calendar)
        let task = PermanentTask()
        let taskID = UUID()
        task.id = taskID
        task.title = "晨跑"
        task.details = "公园三圈"
        task.priority = 5
        task.startHour = 6
        task.endHour = 7
        task.tagIDs = TagCodec.encode([TagCatalog.builtIns[3].id])
        task.reminderEnabled = true
        task.reminderLeadMinutes = 10

        let draft = TaskEditorDraftFactory.editPermanentDraft(
            task,
            referenceDate: selected,
            calendar: calendar
        )

        XCTAssertEqual(draft.id, taskID)
        XCTAssertEqual(draft.kind, .permanent)
        XCTAssertEqual(draft.title, "晨跑")
        XCTAssertEqual(draft.details, "公园三圈")
        XCTAssertEqual(draft.priority, 5)
        XCTAssertTrue(draft.hasTime)
        XCTAssertEqual(draft.startHour, 6)
        XCTAssertEqual(draft.endHour, 7)
        XCTAssertEqual(draft.date, calendar.dayStart(for: selected))
        XCTAssertEqual(draft.tagIDs, [TagCatalog.builtIns[3].id])
        XCTAssertTrue(draft.reminderEnabled)
        XCTAssertEqual(draft.reminderLeadMinutes, 10)
        XCTAssertFalse(draft.isRecurring)
        XCTAssertNil(draft.recurrenceEndDate)
    }

    func testEditPermanentDraftWithoutTimeDisablesReminder() {
        let calendar = makeCalendar()
        let task = PermanentTask()
        task.title = "喝水"
        task.startHour = nil
        task.endHour = nil
        task.reminderEnabled = true
        task.reminderLeadMinutes = 5

        let draft = TaskEditorDraftFactory.editPermanentDraft(
            task,
            referenceDate: day(2026, 12, 24, calendar: calendar),
            calendar: calendar
        )
        XCTAssertEqual(draft.kind, .permanent)
        XCTAssertFalse(draft.hasTime)
        XCTAssertFalse(draft.reminderEnabled)
    }
}
