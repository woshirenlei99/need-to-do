import Dispatch
import Foundation
import SwiftData
import SwiftUI

/// A self-contained, five-column vertical day timeline card.
///
/// The parent only supplies the selected `date` plus the day's `PlannerTask`
/// and `PermanentTask` arrays. Everything else is local to this view: it
/// derives the entries with `ScheduleAssembler.dayEntries`, merges each
/// priority column with `TimelineBuilder.blocks`, measures its own columns
/// from the width it is offered, keeps the priority header fixed, and scrolls
/// the 00:00–24:00 hour grid beneath it.
///
/// Columns run left to right for priorities 5, 4, 3, 2, 1. Each
/// `TimelineBlock` becomes one bevelled slab whose frame spans the block's
/// union of hours; every entry in the block gets its own single-line title in
/// the order `TimelineBuilder` produced.
@MainActor
struct DayTimelineView: View {
    let date: Date
    let tasks: [PlannerTask]
    let permanents: [PermanentTask]

    init(date: Date, tasks: [PlannerTask], permanents: [PermanentTask]) {
        self.date = date
        self.tasks = tasks
        self.permanents = permanents
    }

    var body: some View {
        let blocks = self.blocks
        GeometryReader { proxy in
            let layout = DayTimelineLayout(width: proxy.size.width)
            VStack(spacing: 0) {
                header(layout: layout)
                timeline(layout: layout, blocks: blocks)
            }
            .frame(width: proxy.size.width, height: DayTimelineMetrics.cardHeight, alignment: .top)
            .clipShape(RoundedRectangle(cornerRadius: AppMetrics.sectionRadius, style: .continuous))
            .paperSurface(cornerRadius: AppMetrics.sectionRadius)
        }
        .frame(height: DayTimelineMetrics.cardHeight)
        .frame(maxWidth: .infinity)
    }

    /// Pending dated tasks for the day plus timed permanents that are not
    /// completed on it. `TimelineBuilder` owns the per-priority clustering;
    /// this view never re-merges or splits its blocks.
    private var blocks: [TimelineBlock] {
        // `DayView` already drops deleted SwiftData models before handing the
        // arrays over. Repeating the guard here keeps any other caller from
        // mapping a deleted, invalidated model; reading `modelContext` is the
        // safe way to tell.
        let liveTasks = tasks.filter { $0.modelContext != nil && !$0.isDeleted }
        let livePermanents = permanents.filter { $0.modelContext != nil && !$0.isDeleted }
        let entries = ScheduleAssembler.dayEntries(
            date: date,
            tasks: liveTasks,
            permanents: livePermanents
        )
        return TimelineBuilder.blocks(from: entries)
    }

    // MARK: - Fixed header

    private var headerBackground: some View {
        LinearGradient(
            colors: [Color.brandSoft.opacity(0.55), Color.appBackground.opacity(0.55)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    /// Header lives outside the internal `ScrollView`, so it stays pinned
    /// while the hours scroll. It is built from the very same layout value as
    /// the grid below, which keeps each gem centred over its column.
    private func header(layout: DayTimelineLayout) -> some View {
        let innerHeight = DayTimelineMetrics.headerHeight - 1
        return VStack(spacing: 0) {
            HStack(spacing: layout.columnGap) {
                hourGutterHeader
                    .frame(width: layout.gutterWidth, height: innerHeight)
                ForEach(PriorityPalette.priorities, id: \.self) { priority in
                    priorityHeader(priority: priority)
                        .frame(width: layout.columnWidth, height: innerHeight)
                }
            }
            .padding(.horizontal, layout.innerPadding)
            .frame(width: layout.contentWidth, height: innerHeight, alignment: .center)
            .background { headerBackground }

            Rectangle()
                .fill(Color.hairline)
                .frame(width: layout.contentWidth, height: 1)
        }
        .frame(width: layout.contentWidth, height: DayTimelineMetrics.headerHeight, alignment: .top)
    }

    private var hourGutterHeader: some View {
        VStack(spacing: 2) {
            Image(systemName: "clock")
                .font(.system(size: 11, weight: .semibold))
            Text("小时")
                .font(.system(size: 8.5, weight: .semibold, design: .rounded))
                .lineLimit(1)
        }
        .foregroundStyle(Color.secondaryInk)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("小时刻度")
    }

    private func priorityHeader(priority: Int) -> some View {
        let theme = PriorityPalette.theme(for: priority)
        return VStack(spacing: 3) {
            PriorityGem(priority: priority, size: 20)
            HStack(spacing: 2) {
                Text("P\(priority)")
                    .font(.system(size: 10, weight: .heavy, design: .rounded))
                    .foregroundStyle(Color.ink)
                Text(theme.name)
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.secondaryInk)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("优先级 \(priority)，\(theme.name)")
    }

    // MARK: - Scrollable hour grid

    private func timeline(layout: DayTimelineLayout, blocks: [TimelineBlock]) -> some View {
        let now = Date()
        let calendar = Calendar.planner
        let isToday = calendar.isDate(date, inSameDayAs: now)
        let currentHour: Int? = isToday ? calendar.component(.hour, from: now) : nil

        return ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                timelineContent(layout: layout, blocks: blocks, currentHour: currentHour)
            }
            .frame(width: layout.contentWidth, height: DayTimelineMetrics.viewportHeight)
            .overlay(alignment: .top) {
                if blocks.isEmpty {
                    emptyTimelineHint
                        .padding(.top, 14)
                        .padding(.horizontal, 12)
                }
            }
            .onAppear {
                scrollTimeline(
                    proxy,
                    to: DayTimelineScrollTarget.hour(for: date, blocks: blocks, now: Date()),
                    animated: false
                )
            }
            .onChange(of: date) { _, newDate in
                scrollTimeline(
                    proxy,
                    to: DayTimelineScrollTarget.hour(for: newDate, blocks: blocks, now: Date()),
                    animated: true
                )
            }
        }
        .frame(width: layout.contentWidth, height: DayTimelineMetrics.viewportHeight)
    }

    /// Moves the internal hour grid to `hour`. The hour tick row itself owns
    /// the anchor id, so `.top` lands on that hour's horizontal rule (the
    /// label is offset to sit centred on the line). Jumping one runloop later
    /// lets freshly laid-out rows – including rows rebuilt after a date change
    /// – exist before `scrollTo` asks for them.
    private func scrollTimeline(_ proxy: ScrollViewProxy, to hour: Int, animated: Bool) {
        let anchor = DayTimelineMetrics.hourAnchor(for: hour)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            if animated {
                withAnimation(.easeInOut(duration: 0.28)) {
                    proxy.scrollTo(anchor, anchor: .top)
                }
            } else {
                proxy.scrollTo(anchor, anchor: .top)
            }
        }
    }

    private func timelineContent(
        layout: DayTimelineLayout,
        blocks: [TimelineBlock],
        currentHour: Int?
    ) -> some View {
        ZStack(alignment: .topLeading) {
            hourRows(layout: layout, currentHour: currentHour)
            columnDividerRules(layout: layout)
            bottomBoundary(layout: layout)
            blockLayer(layout: layout, blocks: blocks)
        }
        .frame(width: layout.contentWidth, height: layout.contentHeight, alignment: .topLeading)
    }

    /// 24 rows of 62pt. Each row starts on the hour rule: its top edge is the
    /// hour boundary and the line sits `hourTopInset` points below that edge.
    private func hourRows(layout: DayTimelineLayout, currentHour: Int?) -> some View {
        VStack(spacing: 0) {
            ForEach(0..<24, id: \.self) { hour in
                hourRow(hour: hour, layout: layout, isCurrentHour: currentHour == hour)
                    .id(DayTimelineMetrics.hourAnchor(for: hour))
            }
        }
        .frame(width: layout.contentWidth, height: layout.contentHeight, alignment: .top)
    }

    /// One hour tick: a horizontal rule spanning all five columns, the gutter
    /// label 00:00…23:00 centred on that rule, and a soft brand wash for the
    /// current hour when the selected day is today. The returned row is the
    /// scroll-anchor element (id added by `hourRows`).
    private func hourRow(hour: Int, layout: DayTimelineLayout, isCurrentHour: Bool) -> some View {
        let lineY = DayTimelineMetrics.hourTopInset
        let labelHeight: CGFloat = 14
        let lineHeight: CGFloat = isCurrentHour ? 1.5 : 1
        let lineColor: Color = isCurrentHour ? Color.brand.opacity(0.38) : Color.hairline

        return ZStack(alignment: .topLeading) {
            if isCurrentHour {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.brand.opacity(0.075))
                    .frame(width: layout.columnAreaWidth, height: DayTimelineMetrics.rowHeight - 1)
                    .offset(x: layout.columnAreaMinX, y: lineY)
            }
            Rectangle()
                .fill(lineColor)
                .frame(width: layout.columnAreaWidth, height: lineHeight)
                .offset(x: layout.columnAreaMinX, y: lineY)
            Text(PlannerFormat.hourLabel(hour))
                .font(.system(size: 10, weight: isCurrentHour ? .heavy : .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(isCurrentHour ? Color.ink : Color.secondaryInk)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(width: layout.gutterLabelWidth, height: labelHeight, alignment: .trailing)
                .offset(x: layout.innerPadding, y: lineY - labelHeight / 2)
        }
        .frame(width: layout.contentWidth, height: DayTimelineMetrics.rowHeight, alignment: .topLeading)
    }

    /// Very light vertical guides inside the 3pt gaps keep the five lanes
    /// legible even on an empty stretch of the grid.
    private func columnDividerRules(layout: DayTimelineLayout) -> some View {
        ForEach(0..<4, id: \.self) { index in
            Rectangle()
                .fill(Color.hairline.opacity(0.7))
                .frame(width: 0.75, height: DayTimelineMetrics.rowHeight * 24)
                .offset(x: layout.dividerX(afterColumn: index) - 0.375, y: DayTimelineMetrics.hourTopInset)
        }
    }

    /// The 24:00 boundary below the last row; the content keeps 12pt of
    /// breathing room under it, so a 23:00–24:00 block is never clipped.
    private func bottomBoundary(layout: DayTimelineLayout) -> some View {
        Rectangle()
            .fill(Color.hairline.opacity(0.9))
            .frame(width: layout.columnAreaWidth, height: 1)
            .offset(
                x: layout.columnAreaMinX,
                y: DayTimelineMetrics.hourTopInset + DayTimelineMetrics.rowHeight * 24
            )
    }

    /// Places every `TimelineBlock` from `TimelineBuilder` into its priority
    /// column. Geometry comes straight from the union start/end hours, so a
    /// chained overlap keeps its full union height as one slab.
    private func blockLayer(layout: DayTimelineLayout, blocks: [TimelineBlock]) -> some View {
        ForEach(PriorityPalette.priorities, id: \.self) { priority in
            ForEach(blocks.filter { $0.priority == priority }) { block in
                DayTimelineBlockCard(
                    block: block,
                    width: layout.columnWidth,
                    height: layout.blockHeight(for: block)
                )
                .offset(x: layout.columnX(for: priority), y: layout.blockY(for: block))
            }
        }
    }

    /// Small non-blocking hint over the grid when nothing timed is pending.
    /// It ignores hit testing, so scrolling the grid underneath still works.
    private var emptyTimelineHint: some View {
        HStack(spacing: 9) {
            Image(systemName: "calendar.badge.clock")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Color.brand)
            VStack(alignment: .leading, spacing: 2) {
                Text("当天还没有定时任务")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.ink)
                Text("添加带时段的安排后，会在这里按小时排开")
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.secondaryInk)
            }
            .multilineTextAlignment(.leading)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.surfaceRaised)
                .shadow(color: Color.black.opacity(0.08), radius: 8, x: 0, y: 3)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.hairline, lineWidth: 1)
        }
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("当天还没有定时任务。添加带时段的安排后，会在这里按小时排开。")
    }
}

// MARK: - Block slab

/// One `TimelineBlock`, drawn as a small bevelled slab. Every entry of the
/// merged block shares this single frame and is printed on its own line, in
/// the order stored by `TimelineBuilder` (the first section's ordering).
///
/// The header row (priority gem + compact hour range, plus "+N" when more
/// titles are scrollable) stays pinned inside the block. A one-hour slab with
/// three or more titles switches to a slightly tighter type scale so three
/// complete rows fit; only when the titles genuinely cannot fit does the list
/// fall back to a small inner `ScrollView`, so ordinary blocks never compete
/// with the timeline's own vertical scroll gesture.
@MainActor
private struct DayTimelineBlockCard: View {
    let block: TimelineBlock
    let width: CGFloat
    let height: CGFloat

    private var theme: PriorityTheme { PriorityPalette.theme(for: block.priority) }

    private var cornerRadius: CGFloat {
        min(DayTimelineMetrics.blockCornerRadius, max(7, width * 0.17))
    }
    private var horizontalPadding: CGFloat {
        width < 52 ? 4 : DayTimelineMetrics.blockHorizontalPadding
    }
    private var contentWidth: CGFloat { max(0, width - horizontalPadding * 2) }
    private var entryCount: Int { block.entries.count }

    /// A one-hour slab holding three or more merged titles switches to a
    /// tighter type scale. That lets three whole rows fit (a fourth scrolls);
    /// taller slabs and one/two-title hours keep the comfortable scale.
    private var isCompact: Bool {
        height < DayTimelineMetrics.compactHeightThreshold
            && entryCount >= DayTimelineMetrics.compactEntryThreshold
    }

    private var verticalPadding: CGFloat {
        isCompact ? DayTimelineMetrics.compactVerticalPadding : DayTimelineMetrics.blockVerticalPadding
    }
    private var headerHeight: CGFloat {
        isCompact ? DayTimelineMetrics.compactHeaderHeight : DayTimelineMetrics.blockHeaderHeight
    }
    private var headerSpacing: CGFloat {
        isCompact ? DayTimelineMetrics.compactHeaderSpacing : DayTimelineMetrics.blockHeaderSpacing
    }
    private var gemSize: CGFloat {
        isCompact ? DayTimelineMetrics.compactGemSize : DayTimelineMetrics.blockGemSize
    }
    private var timeFontSize: CGFloat {
        isCompact ? DayTimelineMetrics.compactTimeFontSize : DayTimelineMetrics.blockTimeFontSize
    }
    private var entrySpacing: CGFloat {
        isCompact ? DayTimelineMetrics.compactEntrySpacing : DayTimelineMetrics.blockEntrySpacing
    }

    /// Height left for the title lines once the gem row and paddings are
    /// removed. A comfortable one-hour block gets 32pt; a compact one 38pt.
    private var entriesHeight: CGFloat {
        max(0, height - verticalPadding * 2 - headerHeight - headerSpacing)
    }

    private var showsTime: Bool { width >= 50 }

    /// 9pt compact, 9.5pt for a one-hour block, 10.5pt up to a two-hour
    /// block, and 11pt for taller slabs.
    private var titleFontSize: CGFloat {
        if isCompact { return 9 }
        if height < DayTimelineMetrics.compactHeightThreshold { return 9.5 }
        if height < 130 { return 10.5 }
        return 11
    }

    /// Fixed per-entry row height; keeping it deterministic means the
    /// "does it fit" decision below matches what SwiftUI actually lays out.
    /// The comfortable sizes yield 13 / 14 / 15pt for 9.5 / 10.5 / 11pt
    /// titles; the compact style uses a flat 12pt row at 9pt.
    private var lineHeight: CGFloat {
        isCompact ? DayTimelineMetrics.compactLineHeight : (titleFontSize * 1.3).rounded(.up)
    }

    private var neededEntriesHeight: CGFloat {
        let count = CGFloat(entryCount)
        guard count > 0 else { return 0 }
        return count * lineHeight + max(0, count - 1) * entrySpacing
    }

    /// True only when the titles genuinely cannot fit; ordinary blocks stay
    /// plain views so they never compete with the timeline's scroll gesture.
    private var needsScroll: Bool { neededEntriesHeight > entriesHeight + 0.5 }

    /// Whole title rows that fit in `entriesHeight` (at most the entry
    /// count). When an inner scroll is needed its viewport is capped to this
    /// many rows, so the slab opens on complete lines instead of a half-cut
    /// glyph; the remaining count is surfaced as "+N" in the block header.
    private var wholeRowCount: Int {
        guard entryCount > 0 else { return 0 }
        let pitch = lineHeight + entrySpacing
        let rows = Int(((entriesHeight + entrySpacing + 0.5) / pitch).rounded(.down))
        return min(entryCount, max(1, rows))
    }

    private var hiddenEntryCount: Int {
        guard needsScroll else { return 0 }
        return max(0, entryCount - wholeRowCount)
    }

    /// Height of the title list: all rows when they fit, otherwise exactly
    /// the whole rows the inner scroll viewport can show.
    private var entriesVisibleHeight: CGFloat {
        guard needsScroll else { return entriesHeight }
        let rows = CGFloat(wholeRowCount)
        return rows * lineHeight + max(0, rows - 1) * entrySpacing
    }

    /// Right-hand header copy: the compact hour range (when the column is
    /// wide enough) plus "+N" when an inner scroll hides N more titles.
    /// The "时" suffix is dropped only when "+N" needs the extra room, so
    /// both pieces stay legible instead of shrinking to a sliver.
    private var headerDetail: String {
        let hours = "\(block.startHour)–\(block.endHour)"
        var parts: [String] = []
        if showsTime {
            parts.append(hiddenEntryCount > 0 ? hours : "\(hours)时")
        }
        if hiddenEntryCount > 0 { parts.append("+\(hiddenEntryCount)") }
        return parts.joined(separator: " ")
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            blockBackground
            blockContent
                .padding(.horizontal, horizontalPadding)
                .padding(.vertical, verticalPadding)
        }
        .frame(width: width, height: height, alignment: .topLeading)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.58),
                            Color.white.opacity(0.12),
                            Color.black.opacity(0.22)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
                .allowsHitTesting(false)
        }
        .overlay(alignment: .top) {
            topHighlight
        }
        .shadow(color: theme.deepColor.opacity(0.45), radius: 3, x: 0, y: 2)
        .shadow(color: Color.black.opacity(0.12), radius: 1.5, x: 0, y: 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(DayTimelineAccessibility.label(for: block))
    }

    /// Palette gradient plus a dark vertical wash: the wash deepens the
    /// bottom edge (the slab's "shadow" side) and keeps white titles at a
    /// readable contrast even on the amber P4 gem colour.
    private var blockBackground: some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(theme.gradient)
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(
                    LinearGradient(
                        stops: [
                            Gradient.Stop(color: Color.black.opacity(0.16), location: 0),
                            Gradient.Stop(color: Color.black.opacity(0.07), location: 0.4),
                            Gradient.Stop(color: Color.black.opacity(0.30), location: 1)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
        }
    }

    /// Thin glassy line near the top edge – the bevel highlight.
    private var topHighlight: some View {
        Capsule(style: .continuous)
            .fill(
                LinearGradient(
                    colors: [
                        Color.white.opacity(0),
                        Color.white.opacity(0.5),
                        Color.white.opacity(0)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
            .frame(width: max(12, width - 22), height: 1.4)
            .padding(.top, 2.5)
            .allowsHitTesting(false)
    }

    private var blockContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            blockHeader
                .frame(width: contentWidth, height: headerHeight)
            Color.clear
                .frame(width: contentWidth, height: headerSpacing)
            entriesContainer
                .frame(width: contentWidth, height: entriesVisibleHeight, alignment: .topLeading)
        }
        .frame(
            width: contentWidth,
            height: headerHeight + headerSpacing + entriesVisibleHeight,
            alignment: .topLeading
        )
    }

    /// Gem + compact hour range (+ "+N" when more titles are scrollable).
    /// This row is fixed; only the title list below it can scroll.
    private var blockHeader: some View {
        HStack(alignment: .center, spacing: 2) {
            PriorityGem(priority: block.priority, size: gemSize)
            Spacer(minLength: 0)
            if !headerDetail.isEmpty {
                Text(headerDetail)
                    .font(.system(size: timeFontSize, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Color.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .shadow(color: Color.black.opacity(0.26), radius: 0.6, x: 0, y: 0.8)
            }
        }
    }

    @ViewBuilder
    private var entriesContainer: some View {
        if needsScroll {
            ScrollView(.vertical, showsIndicators: false) {
                entriesStack
                    .frame(width: contentWidth, alignment: .topLeading)
            }
        } else {
            entriesStack
        }
    }

    /// One title per entry, never re-sorted here: the block already carries
    /// its entries in the first section's manual order.
    private var entriesStack: some View {
        VStack(alignment: .leading, spacing: entrySpacing) {
            ForEach(block.entries) { entry in
                entryLine(entry)
            }
        }
    }

    private func entryLine(_ entry: ScheduleEntry) -> some View {
        HStack(alignment: .center, spacing: 3) {
            if entryCount > 1 {
                Circle()
                    .fill(Color.white.opacity(0.64))
                    .frame(width: 2.5, height: 2.5)
            }
            Text(entry.title)
                .font(.system(size: titleFontSize, weight: .semibold, design: .rounded))
                .foregroundStyle(Color.white)
                .lineLimit(1)
                .truncationMode(.tail)
                .minimumScaleFactor(0.85)
                .frame(maxWidth: .infinity, alignment: .leading)
                .shadow(color: Color.black.opacity(0.26), radius: 0.6, x: 0, y: 0.8)
        }
        .frame(height: lineHeight)
    }
}
