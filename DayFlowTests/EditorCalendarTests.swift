import Foundation
import XCTest
@testable import DayFlow

final class EditorCalendarTests: XCTestCase {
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
        hour: Int = 0,
        minute: Int = 0,
        calendar: Calendar
    ) -> Date {
        calendar.date(from: DateComponents(
            year: year, month: month, day: day, hour: hour, minute: minute
        ))!
    }

    func testCalendarEventHoursRoundStartDownAndEndUp() {
        let calendar = makeCalendar()
        let day = date(2026, 12, 24, calendar: calendar)
        let morning = CalendarService.hourRange(
            forStart: date(2026, 12, 24, hour: 9, minute: 30, calendar: calendar),
            end: date(2026, 12, 24, hour: 10, minute: 45, calendar: calendar),
            on: day,
            calendar: calendar
        )
        XCTAssertEqual(morning.startHour, 9)
        XCTAssertEqual(morning.endHour, 11)

        let exact = CalendarService.hourRange(
            forStart: date(2026, 12, 24, hour: 9, calendar: calendar),
            end: date(2026, 12, 24, hour: 10, calendar: calendar),
            on: day,
            calendar: calendar
        )
        XCTAssertEqual(exact.startHour, 9)
        XCTAssertEqual(exact.endHour, 10)
    }

    func testCalendarEventHoursClampToDayBoundsAndNeverProduceEmptyRange() {
        let calendar = makeCalendar()
        let day = date(2026, 12, 24, calendar: calendar)

        let pastMidnight = CalendarService.hourRange(
            forStart: date(2026, 12, 23, hour: 23, calendar: calendar),
            end: date(2026, 12, 24, hour: 0, minute: 15, calendar: calendar),
            on: day,
            calendar: calendar
        )
        XCTAssertEqual(pastMidnight.startHour, 0)
        XCTAssertEqual(pastMidnight.endHour, 1)

        let crossesMidnight = CalendarService.hourRange(
            forStart: date(2026, 12, 24, hour: 23, minute: 30, calendar: calendar),
            end: date(2026, 12, 25, hour: 1, calendar: calendar),
            on: day,
            calendar: calendar
        )
        XCTAssertEqual(crossesMidnight.startHour, 23)
        XCTAssertEqual(crossesMidnight.endHour, 24)

        let invalid = CalendarService.hourRange(
            forStart: date(2026, 12, 24, hour: 9, calendar: calendar),
            end: date(2026, 12, 24, hour: 8, calendar: calendar),
            on: day,
            calendar: calendar
        )
        XCTAssertEqual(invalid.startHour, 9)
        XCTAssertEqual(invalid.endHour, 10)
        XCTAssertGreaterThan(invalid.endHour, invalid.startHour)
    }

    func testCalendarEventApplicabilityAndDisplay() {
        // `timeText` formats in the device's current time zone, so build this
        // fixture with the same planner calendar the display code uses.
        let start = Calendar.planner.date(from: DateComponents(
            year: 2026, month: 12, day: 24, hour: 9, minute: 30
        ))!
        let event = DayCalendarEvent(
            id: "e1", title: "评审", start: start, end: start.addingTimeInterval(3600),
            isAllDay: false, startHour: 9, endHour: 11, calendarName: "工作"
        )
        XCTAssertTrue(event.isSlotApplicable)
        XCTAssertEqual(event.slotText, "09:00–11:00")
        XCTAssertEqual(event.timeText, "09:30–10:30")

        let allDay = DayCalendarEvent(
            id: "e2", title: "生日", start: start, end: start, isAllDay: true,
            startHour: nil, endHour: nil, calendarName: "生活"
        )
        XCTAssertFalse(allDay.isSlotApplicable)
        XCTAssertEqual(allDay.timeText, "全天")

        let zeroLength = DayCalendarEvent(
            id: "e3", title: "无效", start: start, end: start, isAllDay: false,
            startHour: 10, endHour: 10, calendarName: "工作"
        )
        XCTAssertFalse(zeroLength.isSlotApplicable)
    }

    func testLaneDropPayloadAndMidpointRule() {
        let id = UUID()
        XCTAssertEqual(LaneDropPayload.taskID(from: [id.uuidString]), id)
        XCTAssertNil(LaneDropPayload.taskID(from: []))
        XCTAssertNil(LaneDropPayload.taskID(from: ["not-a-uuid"]))
        XCTAssertFalse(DayLaneMetrics.dropIsAfter(locationX: 92))
        XCTAssertTrue(DayLaneMetrics.dropIsAfter(locationX: 92.5))
        XCTAssertTrue(DayLaneMetrics.dropIsAfter(locationX: 150))
        XCTAssertFalse(DayLaneMetrics.dropIsAfter(locationX: 20))
    }
}
