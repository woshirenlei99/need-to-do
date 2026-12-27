import Foundation
import SwiftUI

// MARK: - Geometry

/// Fixed geometry shared by the week header and the hourly grid so the seven
/// day columns line up pixel for pixel. The page owns 16pt side padding, the
/// card owns `cardInset`, the hour labels live in `gutterWidth`, and the seven
/// remaining columns split `gridWidth` equally.
struct WeekLayoutMetrics: Equatable {
    static let pagePadding: CGFloat = AppMetrics.pagePadding
    static let hourCount: Int = 24
    static let hourHeight: CGFloat = 38
    static let cardInset: CGFloat = 8
    static let gutterWidth: CGFloat = 34
    static let headerHeight: CGFloat = 46
    static let blockHorizontalGap: CGFloat = 2.2
    static let blockVerticalGap: CGFloat = 3

    let totalWidth: CGFloat

    init(totalWidth: CGFloat) {
        self.totalWidth = max(0, totalWidth)
    }

    var cardWidth: CGFloat { max(0, totalWidth - Self.pagePadding * 2) }
    var gridLeading: CGFloat { Self.cardInset + Self.gutterWidth }
    var gridWidth: CGFloat { max(0, cardWidth - gridLeading - Self.cardInset) }
    var columnWidth: CGFloat { gridWidth / 7 }
    var gridHeight: CGFloat { Self.hourHeight * CGFloat(Self.hourCount) }
}

/// The resolved frame of one `WeekBlock` inside the grid card. Kept as a pure
/// value so placement can be reviewed and unit-checked without SwiftUI.
struct WeekBlockLayout: Equatable {
    let x: CGFloat
    let y: CGFloat
    let width: CGFloat
    let height: CGFloat
    let cornerRadius: CGFloat
    let showsPriority: Bool
}

// MARK: - Pure math

enum WeekOverviewMath {
    /// Hour labels are drawn every three hours so the 34pt gutter never crowds;
    /// every hour still has its own horizontal line.
    static let labelledHours: [Int] = Array(stride(from: 0, to: 24, by: 3))

    static func weekDays(forWeekStart weekStart: Date, calendar: Calendar = .planner) -> [Date] {
        let start = calendar.weekStart(for: weekStart)
        return (0..<7).map { calendar.day(after: start, by: $0) }
    }

    static func todayIndex(
        in weekDays: [Date],
        today: Date = Date(),
        calendar: Calendar = .planner
    ) -> Int? {
        let target = calendar.dayStart(for: today)
        return weekDays.firstIndex { calendar.isDate($0, inSameDayAs: target) }
    }

    /// Reading order: day by day, then top to bottom, then lane, then priority.
    static func sortedBlocks(_ blocks: [WeekBlock]) -> [WeekBlock] {
        blocks.sorted { lhs, rhs in
            if lhs.dayIndex != rhs.dayIndex { return lhs.dayIndex < rhs.dayIndex }
            if lhs.startHour != rhs.startHour { return lhs.startHour < rhs.startHour }
            if lhs.laneIndex != rhs.laneIndex { return lhs.laneIndex < rhs.laneIndex }
            if lhs.priority != rhs.priority { return lhs.priority > rhs.priority }
            return lhs.id < rhs.id
        }
    }

    /// Places a block from the values produced by `WeekBuilder`:
    /// dayIndex → x column, startHour/endHour → y range, laneIndex/laneCount →
    /// horizontal split inside that day's column. Hour values are clamped to
    /// 0...24 defensively; valid `WeekBuilder` output is never altered.
    static func blockLayout(for block: WeekBlock, metrics: WeekLayoutMetrics) -> WeekBlockLayout {
        let hourCount = WeekLayoutMetrics.hourCount
        let start = min(max(block.startHour, 0), hourCount)
        let end = min(max(block.endHour, start), hourCount)
        let dayIndex = min(max(block.dayIndex, 0), 6)
        let laneCount = max(1, block.laneCount)
        let laneIndex = min(max(block.laneIndex, 0), laneCount - 1)

        let laneWidth = metrics.columnWidth / CGFloat(laneCount)
        let x = metrics.gridLeading
            + CGFloat(dayIndex) * metrics.columnWidth
            + CGFloat(laneIndex) * laneWidth
            + WeekLayoutMetrics.blockHorizontalGap / 2
        let width = max(2, laneWidth - WeekLayoutMetrics.blockHorizontalGap)

        let y = CGFloat(start) * WeekLayoutMetrics.hourHeight
            + WeekLayoutMetrics.blockVerticalGap / 2
        let height = max(
            4,
            CGFloat(max(1, end - start)) * WeekLayoutMetrics.hourHeight
                - WeekLayoutMetrics.blockVerticalGap
        )

        let cornerRadius = min(6, max(2.5, width * 0.3))
        // A one-hour block that is two lanes wide is about 20 × 35pt: enough
        // room for a tiny priority digit. Three lanes or more stays pure colour.
        let showsPriority = end > start && width >= 17 && height >= 18

        return WeekBlockLayout(
            x: x,
            y: y,
            width: width,
            height: height,
            cornerRadius: cornerRadius,
            showsPriority: showsPriority
        )
    }

    static func dayLabel(_ day: Date, calendar: Calendar = .planner) -> String {
        "\(PlannerFormat.monthDay(day, calendar: calendar)) \(PlannerFormat.weekdayShort(day, calendar: calendar))"
    }

    static func dayAccessibilityLabel(
        _ day: Date,
        isToday: Bool,
        calendar: Calendar = .planner
    ) -> String {
        let base = dayLabel(day, calendar: calendar)
        return isToday ? "\(base)，今天" : base
    }

    /// Date + time range + priority + title are always spoken, even though the
    /// narrow visible chip can only fit a colour and (sometimes) a digit.
    static func blockAccessibilityLabel(
        for block: WeekBlock,
        day: Date,
        calendar: Calendar = .planner
    ) -> String {
        let trimmedTitle = block.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let displayTitle = trimmedTitle.isEmpty ? "未命名任务" : trimmedTitle
        let theme = PriorityPalette.theme(for: block.priority)
        return "\(dayLabel(day, calendar: calendar))，\(PlannerFormat.hourRange(block.startHour, block.endHour))，优先级 \(block.priority) \(theme.name)，\(displayTitle)"
    }
}

// MARK: - Block chip

/// One coloured time block. Tapping it opens that day in the day view; its
/// accessibility label always carries the full title and time range.
@MainActor
struct WeekBlockChip: View {
    let block: WeekBlock
    let day: Date
    let layout: WeekBlockLayout
    let onSelect: () -> Void

    var body: some View {
        let theme = PriorityPalette.theme(for: block.priority)
        let shape = RoundedRectangle(cornerRadius: layout.cornerRadius, style: .continuous)

        Button(action: onSelect) {
            ZStack(alignment: .topLeading) {
                shape.fill(theme.gradient)
                shape.fill(
                    LinearGradient(
                        colors: [Color.white.opacity(0.24), Color.white.opacity(0.02)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                if layout.showsPriority {
                    Text("\(block.priority)")
                        .font(.system(size: 8.5, weight: .heavy, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Color.white.opacity(0.96))
                        .padding(.leading, 3)
                        .padding(.top, 2.5)
                        .shadow(color: Color.black.opacity(0.2), radius: 0.5, x: 0, y: 0.5)
                }
            }
            .frame(width: layout.width, height: layout.height, alignment: .topLeading)
            .clipShape(shape)
            .overlay(
                shape.strokeBorder(Color.white.opacity(0.24), lineWidth: 0.8)
            )
            .shadow(color: theme.deepColor.opacity(0.28), radius: 2.5, x: 0, y: 1.2)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .offset(x: layout.x, y: layout.y)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(WeekOverviewMath.blockAccessibilityLabel(for: block, day: day))
        .accessibilityHint("打开当天日视图")
        .accessibilityAddTraits(.isButton)
    }
}
