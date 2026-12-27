import Foundation
import SwiftUI

// MARK: - Geometry

/// Fixed size constants for the month calendar. Cell height never depends on
/// the number of tasks, so a month with 31 busy days and a month with none
/// share the exact same grid rhythm.
enum MonthOverviewLayout {
    static let pagePadding: CGFloat = AppMetrics.pagePadding
    static let cardInnerPadding: CGFloat = 8
    static let columnSpacing: CGFloat = 4
    static let rowSpacing: CGFloat = 4
    static let cellHeight: CGFloat = 64
    static let cellCornerRadius: CGFloat = 14
    static let weekdayHeaderHeight: CGFloat = 20

    /// Seven equal flexible columns; width is derived from the card, never
    /// hard-coded, so all seven days fit every iPhone portrait width.
    static var columns: [GridItem] {
        Array(
            repeating: GridItem(.flexible(minimum: 0), spacing: columnSpacing),
            count: MonthGridBuilder.columnCount
        )
    }
}

// MARK: - Model

struct MonthGridCell: Identifiable, Equatable {
    let id: Int
    let date: Date?
    let dayNumber: Int?
    let count: Int
    let isToday: Bool
    let isSelected: Bool
}

struct MonthGridModel: Equatable {
    let monthStart: Date
    let weekdaySymbols: [String]
    let leadingBlankCount: Int
    let dayCount: Int
    let rowCount: Int
    let cells: [MonthGridCell]

    var trailingBlankCount: Int {
        max(0, rowCount * MonthGridBuilder.columnCount - leadingBlankCount - dayCount)
    }
}

// MARK: - Builder

/// Pure calendar-grid builder. A month renders as five or six Monday-first
/// weeks (35–42 cells): five-row months stay compact, six-row months grow by
/// exactly one row, and the tail is always padded with empty cells. The
/// leading blanks come from `weekday` + `firstWeekday`.
enum MonthGridBuilder {
    static let minRowCount = 5
    static let maxRowCount = 6
    static let columnCount = 7

    static func build(
        monthStart: Date,
        counts: [Date: Int],
        selectedDate: Date,
        today: Date = Date(),
        calendar: Calendar = .planner
    ) -> MonthGridModel {
        let start = calendar.monthStart(for: monthStart)
        let dayRange = calendar.range(of: .day, in: .month, for: start)
        let dayCount = dayRange?.count ?? 0

        // Monday-first leading blanks derived from Calendar, not hard-coded.
        let firstWeekday = calendar.firstWeekday
        let startWeekday = calendar.component(.weekday, from: start)
        let leading = ((startWeekday - firstWeekday) % 7 + 7) % 7

        // Weekday header follows the same firstWeekday as the grid: with
        // Calendar.planner this is 一 二 三 四 五 六 日.
        let weekAnchor = calendar.weekStart(for: start)
        let weekdaySymbols = (0..<Self.columnCount).map { offset in
            PlannerFormat.weekdayNarrow(calendar.day(after: weekAnchor, by: offset), calendar: calendar)
        }

        let selectedDay = calendar.dayStart(for: selectedDate)
        let todayDay = calendar.dayStart(for: today)

        // Natural weeks for this month, clamped to 5...6 rows. A 28-day
        // February that starts on Monday still gets the five-row minimum.
        let neededRows = (leading + dayCount + Self.columnCount - 1) / Self.columnCount
        let rows = min(Self.maxRowCount, max(Self.minRowCount, neededRows))
        let totalCells = rows * Self.columnCount
        var cells: [MonthGridCell] = []
        cells.reserveCapacity(totalCells)

        for index in 0..<totalCells {
            let offset = index - leading
            guard offset >= 0, offset < dayCount,
                  let rawDate = calendar.date(byAdding: .day, value: offset, to: start) else {
                cells.append(
                    MonthGridCell(
                        id: index,
                        date: nil,
                        dayNumber: nil,
                        count: 0,
                        isToday: false,
                        isSelected: false
                    )
                )
                continue
            }

            let date = calendar.dayStart(for: rawDate)
            cells.append(
                MonthGridCell(
                    id: index,
                    date: date,
                    dayNumber: offset + 1,
                    count: max(0, counts[date] ?? 0),
                    isToday: calendar.isDate(date, inSameDayAs: todayDay),
                    isSelected: calendar.isDate(date, inSameDayAs: selectedDay)
                )
            )
        }

        return MonthGridModel(
            monthStart: start,
            weekdaySymbols: weekdaySymbols,
            leadingBlankCount: leading,
            dayCount: dayCount,
            rowCount: rows,
            cells: cells
        )
    }
}

// MARK: - Cell

/// A single month cell. The visible content is strictly the date number plus
/// the day's task total (including a visible 0); completion state, titles,
/// priorities, tags and hours never appear here.
@MainActor
struct MonthDayCellView: View {
    @Environment(\.colorScheme) private var colorScheme

    let cell: MonthGridCell
    let height: CGFloat
    let onSelect: (Date) -> Void

    var body: some View {
        if let date = cell.date, let dayNumber = cell.dayNumber {
            Button {
                onSelect(date)
            } label: {
                content(dayNumber: dayNumber)
            }
            .buttonStyle(SoftPressButtonStyle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityText())
            .accessibilityHint("打开当天日视图")
            .accessibilityAddTraits(.isButton)
        } else {
            Color.clear
                .frame(maxWidth: .infinity)
                .frame(height: height)
                .accessibilityHidden(true)
        }
    }

    private func content(dayNumber: Int) -> some View {
        VStack(spacing: 5) {
            dateBadge(dayNumber: dayNumber)
            countBadge
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .background(cellBackground)
        .contentShape(
            RoundedRectangle(cornerRadius: MonthOverviewLayout.cellCornerRadius, style: .continuous)
        )
    }

    private func dateBadge(dayNumber: Int) -> some View {
        ZStack {
            if cell.isToday {
                Circle()
                    .fill(Color.brand)
                    .frame(width: 28, height: 28)
                    .shadow(color: Color.brand.opacity(0.28), radius: 4, x: 0, y: 2)
            } else if cell.isSelected {
                Circle()
                    .fill(Color.brandSoft)
                    .frame(width: 28, height: 28)
                    .overlay(Circle().stroke(Color.brand.opacity(0.38), lineWidth: 1))
            }
            Text("\(dayNumber)")
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(dateNumberColor)
        }
        .frame(width: 28, height: 28)
    }

    private var dateNumberColor: Color {
        if cell.isToday {
            // Match the week header: white on the terracotta disc in light
            // mode, dark ink on the lighter dark-mode brand in dark mode.
            return colorScheme == .dark ? Color.appBackground : Color.white
        }
        return cell.isSelected ? Color.brand : Color.ink
    }

    private var countBadge: some View {
        let hasTasks = cell.count > 0
        return Text("\(cell.count)")
            .font(.system(size: 11.5, weight: .bold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(hasTasks ? Color.brand : Color.secondaryInk.opacity(0.85))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, 6)
            .frame(minWidth: 28, minHeight: 20)
            .background(
                Capsule(style: .continuous)
                    .fill(hasTasks ? Color.brandSoft : Color.hairline.opacity(0.28))
            )
            .overlay(
                Capsule(style: .continuous)
                    .stroke(
                        hasTasks ? Color.brand.opacity(0.20) : Color.hairline.opacity(0.55),
                        lineWidth: 1
                    )
            )
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private var cellBackground: some View {
        let shape = RoundedRectangle(
            cornerRadius: MonthOverviewLayout.cellCornerRadius,
            style: .continuous
        )
        if cell.isToday {
            shape
                .fill(Color.brand.opacity(0.07))
                .overlay(shape.stroke(Color.brand.opacity(0.28), lineWidth: 1))
        } else if cell.isSelected {
            shape
                .fill(Color.brandSoft.opacity(0.65))
                .overlay(shape.stroke(Color.brand.opacity(0.26), lineWidth: 1))
        } else {
            Color.clear
        }
    }

    private func accessibilityText() -> String {
        guard let date = cell.date else { return "" }
        var parts: [String] = [
            "\(PlannerFormat.monthDay(date)) \(PlannerFormat.weekdayShort(date))"
        ]
        if cell.isToday { parts.append("今天") }
        if cell.isSelected && !cell.isToday { parts.append("已选中") }
        parts.append("\(cell.count) 项任务")
        return parts.joined(separator: "，")
    }
}
