import Foundation
import XCTest
@testable import DayFlow

final class OverviewSupportTests: XCTestCase {
    private func makeCalendar() -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "zh_CN")
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        calendar.firstWeekday = 2
        calendar.minimumDaysInFirstWeek = 4
        return calendar
    }

    private func day(_ year: Int, _ month: Int, _ day: Int, calendar: Calendar) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }

    func testMonthGridDecember2026StartsOnMondayWithOneLeadingBlank() {
        let calendar = makeCalendar()
        let monthStart = day(2026, 12, 1, calendar: calendar)
        let selected = day(2026, 12, 24, calendar: calendar)
        let model = MonthGridBuilder.build(
            monthStart: monthStart,
            counts: [day(2026, 12, 24, calendar: calendar): 5],
            selectedDate: selected,
            today: selected,
            calendar: calendar
        )

        XCTAssertEqual(model.weekdaySymbols, ["一", "二", "三", "四", "五", "六", "日"])
        XCTAssertEqual(model.dayCount, 31)
        XCTAssertEqual(model.leadingBlankCount, 1)
        XCTAssertEqual(model.rowCount, 5)
        XCTAssertEqual(model.cells.count, 35)
        XCTAssertNil(model.cells[0].date)
        XCTAssertNil(model.cells[0].dayNumber)
        XCTAssertEqual(model.cells[1].dayNumber, 1)
        XCTAssertEqual(model.cells[1].date, monthStart)
        XCTAssertEqual(model.cells[24].dayNumber, 24)
        XCTAssertEqual(model.cells[24].count, 5)
        XCTAssertTrue(model.cells[24].isToday)
        XCTAssertTrue(model.cells[24].isSelected)
        XCTAssertEqual(model.cells[1].count, 0)
        XCTAssertNil(model.cells[34].date)
        XCTAssertEqual(model.trailingBlankCount, 3)
    }

    func testMonthGridAugust2026NeedsSixRowsAndKeepsAllDatesInOrder() {
        let calendar = makeCalendar()
        let monthStart = day(2026, 8, 1, calendar: calendar)
        let model = MonthGridBuilder.build(
            monthStart: monthStart,
            counts: [:],
            selectedDate: day(2026, 7, 15, calendar: calendar),
            today: day(2026, 8, 31, calendar: calendar),
            calendar: calendar
        )

        XCTAssertEqual(calendar.component(.weekday, from: monthStart), 7)
        XCTAssertEqual(model.leadingBlankCount, 5)
        XCTAssertEqual(model.rowCount, 6)
        XCTAssertEqual(model.cells.count, 42)
        XCTAssertEqual(model.cells[5].dayNumber, 1)
        XCTAssertEqual(model.cells[35].dayNumber, 31)
        XCTAssertTrue(model.cells[35].isToday)
        XCTAssertFalse(model.cells[35].isSelected)
        XCTAssertNil(model.cells[41].date)
        XCTAssertEqual(model.trailingBlankCount, 6)
        XCTAssertEqual(model.cells.compactMap(\.dayNumber), Array(1...31))
    }

    func testMonthGridClampsNegativeCountsAndFillsBlanksWithZero() {
        let calendar = makeCalendar()
        let monthStart = day(2026, 12, 1, calendar: calendar)
        let dec24 = day(2026, 12, 24, calendar: calendar)
        let model = MonthGridBuilder.build(
            monthStart: monthStart,
            counts: [dec24: -3],
            selectedDate: dec24,
            today: dec24,
            calendar: calendar
        )
        XCTAssertEqual(model.cells[24].count, 0)
        XCTAssertTrue(model.cells.filter { $0.date == nil }.allSatisfy { $0.count == 0 })
    }

    func testWeekOverviewBlockLayoutSplitsOverlapLanesInsideOneDayColumn() {
        let metrics = WeekLayoutMetrics(totalWidth: 390)
        XCTAssertEqual(metrics.cardWidth, 358, accuracy: 0.001)
        XCTAssertEqual(
            metrics.gridLeading + metrics.columnWidth * 7 + WeekLayoutMetrics.cardInset,
            metrics.cardWidth,
            accuracy: 0.001
        )

        let entryID = UUID()
        let laneA = WeekBlock(
            id: "a", entryID: entryID, dayIndex: 2, laneIndex: 0, laneCount: 2,
            startHour: 9, endHour: 11, priority: 5, title: "A"
        )
        let laneB = WeekBlock(
            id: "b", entryID: UUID(), dayIndex: 2, laneIndex: 1, laneCount: 2,
            startHour: 10, endHour: 12, priority: 4, title: "B"
        )
        let layoutA = WeekOverviewMath.blockLayout(for: laneA, metrics: metrics)
        let layoutB = WeekOverviewMath.blockLayout(for: laneB, metrics: metrics)

        let columnStart = metrics.gridLeading + 2 * metrics.columnWidth
        XCTAssertGreaterThanOrEqual(layoutA.x, columnStart)
        XCTAssertLessThanOrEqual(layoutA.x + layoutA.width, columnStart + metrics.columnWidth + 0.001)
        XCTAssertGreaterThanOrEqual(layoutB.x, layoutA.x + layoutA.width)
        XCTAssertLessThanOrEqual(layoutB.x + layoutB.width, columnStart + metrics.columnWidth + 0.001)
        XCTAssertEqual(layoutA.y, 9 * WeekLayoutMetrics.hourHeight + WeekLayoutMetrics.blockVerticalGap / 2, accuracy: 0.001)
        XCTAssertEqual(layoutA.height, 2 * WeekLayoutMetrics.hourHeight - WeekLayoutMetrics.blockVerticalGap, accuracy: 0.001)
        XCTAssertEqual(layoutA.width, layoutB.width, accuracy: 0.001)
    }

    func testWeekOverviewSortsBlocksInReadingOrderAndBuildsAccessibleLabel() {
        let calendar = makeCalendar()
        let tuesday = day(2026, 12, 22, calendar: calendar)
        let entryID = UUID()
        let late = WeekBlock(
            id: "late", entryID: entryID, dayIndex: 2, laneIndex: 0, laneCount: 1,
            startHour: 10, endHour: 11, priority: 1, title: "晚"
        )
        let early = WeekBlock(
            id: "early", entryID: UUID(), dayIndex: 1, laneIndex: 0, laneCount: 1,
            startHour: 10, endHour: 11, priority: 5, title: "早"
        )
        XCTAssertEqual(WeekOverviewMath.sortedBlocks([late, early]).map(\.id), ["early", "late"])

        let label = WeekOverviewMath.blockAccessibilityLabel(for: late, day: tuesday, calendar: calendar)
        XCTAssertTrue(label.contains("12月22日"))
        XCTAssertTrue(label.contains("周二"))
        XCTAssertTrue(label.contains("10:00–11:00"))
        XCTAssertTrue(label.contains("优先级 1"))
        XCTAssertTrue(label.contains("晚"))
    }
}
