import Foundation
import XCTest
@testable import DayFlow

final class TimelineSupportTests: XCTestCase {
    private func makeCalendar() -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "zh_CN")
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        calendar.firstWeekday = 2
        return calendar
    }

    private func day(_ year: Int, _ month: Int, _ day: Int, hour: Int = 0, minute: Int = 0, calendar: Calendar) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    private func block(priority: Int = 5, start: Int = 9, end: Int = 11, titles: [String] = ["A", "B"]) -> TimelineBlock {
        let day = Date(timeIntervalSince1970: 1_800_000_000)
        let entries = titles.enumerated().map { index, title in
            ScheduleEntry(
                id: UUID(),
                title: title,
                date: day,
                startHour: start,
                endHour: end,
                priority: priority,
                sortOrder: Double(index * 10),
                createdAt: Date(timeIntervalSince1970: 0),
                isCompleted: false,
                isPermanent: false
            )
        }
        return TimelineBlock(
            id: "\(priority)-\(start)",
            priority: priority,
            startHour: start,
            endHour: end,
            entries: entries
        )
    }

    func testTimelineColumnsAlignHeaderAndGridFromSameLayout() {
        let layout = DayTimelineLayout(width: 361)
        XCTAssertEqual(layout.columnWidth, 60, accuracy: 0.001)
        XCTAssertEqual(layout.contentWidth, 361, accuracy: 0.001)
        XCTAssertEqual(layout.columnX(for: 5), 43, accuracy: 0.001)
        XCTAssertEqual(layout.columnX(for: 4), 106, accuracy: 0.001)
        XCTAssertEqual(layout.columnX(for: 1) + layout.columnWidth, 355, accuracy: 0.001)
        XCTAssertEqual(layout.columnAreaWidth, 312, accuracy: 0.001)
        XCTAssertEqual(layout.columnX(for: 1) + layout.columnWidth + layout.innerPadding, layout.contentWidth, accuracy: 0.001)
    }

    func testBlockPositionAndHeightLineUpWithHourRules() {
        let layout = DayTimelineLayout(width: 361)
        let twoHours = block(start: 9, end: 11)
        XCTAssertEqual(layout.blockY(for: twoHours), 8 + 9 * 62 + 2.5, accuracy: 0.001)
        XCTAssertEqual(layout.blockHeight(for: twoHours), 2 * 62 - 5, accuracy: 0.001)
        let oneHour = block(start: 0, end: 1)
        XCTAssertEqual(layout.blockY(for: oneHour), 10.5, accuracy: 0.001)
        XCTAssertEqual(layout.blockHeight(for: oneHour), 57, accuracy: 0.001)
        XCTAssertEqual(layout.contentHeight, 8 + 24 * 62 + 12, accuracy: 0.001)
        XCTAssertEqual(DayTimelineMetrics.viewportHeight, 720 - 58, accuracy: 0.001)
    }

    func testTimelineScrollTargetUsesCurrentHourEarliestTaskOrEight() {
        let calendar = makeCalendar()
        let selected = day(2026, 12, 24, calendar: calendar)
        let now = day(2026, 12, 24, hour: 15, minute: 30, calendar: calendar)
        let taskBlock = block(start: 9, end: 11)

        XCTAssertEqual(
            DayTimelineScrollTarget.hour(for: selected, blocks: [], now: now, calendar: calendar),
            15
        )
        let otherDay = day(2026, 12, 25, calendar: calendar)
        XCTAssertEqual(
            DayTimelineScrollTarget.hour(for: otherDay, blocks: [block(start: 14, end: 15), taskBlock], now: now, calendar: calendar),
            9
        )
        XCTAssertEqual(
            DayTimelineScrollTarget.hour(for: otherDay, blocks: [], now: now, calendar: calendar),
            8
        )
        let lateNow = day(2026, 12, 24, hour: 23, minute: 55, calendar: calendar)
        XCTAssertEqual(
            DayTimelineScrollTarget.hour(for: selected, blocks: [], now: lateNow, calendar: calendar),
            23
        )
    }

    func testTimelineAccessibilityListsEveryTitleInStoredOrder() {
        let merged = block(priority: 5, start: 9, end: 11, titles: ["第一", "第二", "第三"])
        let label = DayTimelineAccessibility.label(for: merged)
        XCTAssertTrue(label.contains("优先级 5 紧要"))
        XCTAssertTrue(label.contains("09:00–11:00"))
        XCTAssertTrue(label.contains("共 3 项"))
        XCTAssertTrue(label.contains("第一、第二、第三"))
        XCTAssertLessThan(label.range(of: "第一")!.lowerBound, label.range(of: "第二")!.lowerBound)
        XCTAssertLessThan(label.range(of: "第二")!.lowerBound, label.range(of: "第三")!.lowerBound)
    }
}
