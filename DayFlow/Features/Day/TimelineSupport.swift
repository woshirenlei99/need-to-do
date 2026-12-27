import Foundation
import SwiftUI

// MARK: - Metrics

/// Fixed geometry for the five-column day timeline. The header and the
/// scrolling grid both derive their widths from `DayTimelineLayout`, so the
/// gem columns above can never drift away from the block columns below.
enum DayTimelineMetrics {
    /// Total height of the self-contained timeline card.
    static let cardHeight: CGFloat = 720
    /// Height of the sticky header; the 24-hour grid scrolls beneath it.
    static let headerHeight: CGFloat = 58
    /// Vertical space allocated to one hour.
    static let rowHeight: CGFloat = 62
    /// Breathing room above 00:00 and below 24:00 inside the scroll content.
    /// It also lets the hour label sit centred on the 00:00 rule without
    /// being clipped when hour 00:00 is scrolled to the top.
    static let hourTopInset: CGFloat = 8
    static let hourBottomInset: CGFloat = 12
    /// Horizontal rhythm: 6pt inner padding on each side, a 34pt hour gutter,
    /// 3pt between the gutter and the first column and 3pt between columns.
    /// On a 361pt card (iPhone 15 Pro portrait minus 16pt page padding) the
    /// five equal columns come out at 60pt each.
    static let innerHorizontalPadding: CGFloat = 6
    static let gutterWidth: CGFloat = 34
    static let gutterLabelTrailingInset: CGFloat = 4
    static let columnGap: CGFloat = 3
    /// Blocks sit a hair inside their hour bounds so touching hours stay
    /// visually separate while still lining up with the hour rules.
    static let blockVerticalInset: CGFloat = 2.5
    static let blockCornerRadius: CGFloat = 9.5
    static let blockHorizontalPadding: CGFloat = 5
    static let blockVerticalPadding: CGFloat = 4.5
    static let blockHeaderHeight: CGFloat = 14
    static let blockHeaderSpacing: CGFloat = 2
    static let blockEntrySpacing: CGFloat = 2
    static let blockGemSize: CGFloat = 14
    static let blockTimeFontSize: CGFloat = 8
    /// Dense one-hour slabs (three or more merged titles) switch to a tighter
    /// type scale so all three rows fit whole without scrolling; a fourth
    /// title then scrolls three complete rows at a time. Taller blocks keep
    /// the comfortable scale and scroll only when their rows overflow.
    static let compactHeightThreshold: CGFloat = 72
    static let compactEntryThreshold: Int = 3
    static let compactVerticalPadding: CGFloat = 3
    static let compactHeaderHeight: CGFloat = 12
    static let compactHeaderSpacing: CGFloat = 1
    static let compactEntrySpacing: CGFloat = 1
    static let compactGemSize: CGFloat = 12
    static let compactTimeFontSize: CGFloat = 8
    static let compactLineHeight: CGFloat = 12

    /// Height of the internal `ScrollView` viewport (card minus header).
    static var viewportHeight: CGFloat { cardHeight - headerHeight }

    /// Stable scroll anchor attached to every hour tick row. The prefix keeps
    /// these ids apart from anchors used by the parent day screen.
    static func hourAnchor(for hour: Int) -> String {
        "day-timeline-hour-\(min(max(hour, 0), 23))"
    }
}

// MARK: - Layout

/// Width-derived geometry shared by the fixed header and the scrolling grid.
struct DayTimelineLayout {
    let width: CGFloat

    var innerPadding: CGFloat { DayTimelineMetrics.innerHorizontalPadding }
    var gutterWidth: CGFloat { DayTimelineMetrics.gutterWidth }
    var columnGap: CGFloat { DayTimelineMetrics.columnGap }

    /// Width of the trailing-aligned hour labels inside the gutter.
    var gutterLabelWidth: CGFloat { gutterWidth - DayTimelineMetrics.gutterLabelTrailingInset }

    /// Five equal columns after the gutter:
    /// `innerPadding + gutter + gap + 5 columns + 4 gaps + innerPadding`.
    var columnWidth: CGFloat {
        let fixed = innerPadding * 2 + gutterWidth + columnGap * 5
        return max(1, (width - fixed) / 5)
    }

    /// Equals `width` at every realistic phone width; derived from the same
    /// column maths so header and grid share one source of truth.
    var contentWidth: CGFloat {
        innerPadding * 2 + gutterWidth + columnGap * 5 + columnWidth * 5
    }

    /// X of the first priority column, after the gutter and its 3pt gap.
    var columnAreaMinX: CGFloat { innerPadding + gutterWidth + columnGap }

    /// Width spanned by the five columns plus the gaps between them. Hour
    /// rules and the current-hour wash use exactly this span.
    var columnAreaWidth: CGFloat { columnWidth * 5 + columnGap * 4 }

    /// Full height of the scrolling content: 00:00 rule to 24:00 boundary
    /// plus the top/bottom breathing room.
    var contentHeight: CGFloat {
        DayTimelineMetrics.hourTopInset
            + DayTimelineMetrics.rowHeight * 24
            + DayTimelineMetrics.hourBottomInset
    }

    /// Left edge of the column showing `priority` (5 → 1, left to right).
    func columnX(for priority: Int) -> CGFloat {
        let index = PriorityPalette.priorities.firstIndex(of: priority) ?? 0
        return columnAreaMinX + CGFloat(index) * (columnWidth + columnGap)
    }

    /// X centre of the 3pt gap after column `index` (0...3).
    func dividerX(afterColumn index: Int) -> CGFloat {
        let columnEnd = columnAreaMinX + CGFloat(index) * (columnWidth + columnGap) + columnWidth
        return columnEnd + columnGap / 2
    }

    /// Top edge of a block: exact hour line + a small inset. Valid
    /// `TimelineBuilder` hours are 0...24; anything else is clamped so the
    /// card can never draw outside its 24-hour canvas.
    func blockY(for block: TimelineBlock) -> CGFloat {
        let start = min(max(block.startHour, 0), 23)
        return DayTimelineMetrics.hourTopInset
            + CGFloat(start) * DayTimelineMetrics.rowHeight
            + DayTimelineMetrics.blockVerticalInset
    }

    /// Height of a block: its hour span minus the 2.5pt inset at both ends.
    /// A one-hour block is 62 - 5 = 57pt tall; a 09:00–11:00 union is 119pt.
    func blockHeight(for block: TimelineBlock) -> CGFloat {
        let start = min(max(block.startHour, 0), 23)
        let end = min(max(block.endHour, start + 1), 24)
        let hours = CGFloat(end - start)
        return max(1, hours * DayTimelineMetrics.rowHeight - DayTimelineMetrics.blockVerticalInset * 2)
    }
}

// MARK: - Default scroll position

/// Chooses which hour the timeline reveals when it first appears, and again
/// whenever `date` changes.
enum DayTimelineScrollTarget {
    /// Today → current hour; another day → the earliest block's start hour;
    /// no blocks → 08:00. Always clamped to 00...23 before it reaches an
    /// anchor, even if the system clock or a caller hands over odd values.
    static func hour(
        for date: Date,
        blocks: [TimelineBlock],
        now: Date = Date(),
        calendar: Calendar = .planner
    ) -> Int {
        let raw: Int
        if calendar.isDate(date, inSameDayAs: now) {
            raw = calendar.component(.hour, from: now)
        } else if let earliest = blocks.map(\.startHour).min() {
            raw = earliest
        } else {
            raw = 8
        }
        return min(max(raw, 0), 23)
    }
}

// MARK: - Accessibility copy

/// Spoken description for one merged block: priority, hour range, and every
/// title in the order the block stores them (the first section's order).
enum DayTimelineAccessibility {
    static func label(for block: TimelineBlock) -> String {
        let theme = PriorityPalette.theme(for: block.priority)
        let range = PlannerFormat.hourRange(block.startHour, block.endHour)
        let titles = block.entries
            .map { entry -> String in
                let trimmed = entry.title.trimmingCharacters(in: .whitespacesAndNewlines)
                return trimmed.isEmpty ? "未命名任务" : trimmed
            }
            .joined(separator: "、")
        let countText = block.entries.count > 1 ? "，共 \(block.entries.count) 项" : ""
        return "优先级 \(block.priority)，\(theme.name)，\(range)\(countText)：\(titles)"
    }
}
