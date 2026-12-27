import Foundation
import SwiftData
import SwiftUI

/// The weekly overview: seven Monday-first day columns on a 24-hour grid.
/// Every block comes straight from `ScheduleAssembler` + `WeekBuilder`; this
/// view only paints geometry and routes taps to `AppState.selectDay(_:)`.
@MainActor
struct WeekView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.colorScheme) private var colorScheme
    @Query private var tasks: [PlannerTask]
    @Query private var permanents: [PermanentTask]

    var body: some View {
        NavigationStack {
            GeometryReader { proxy in
                let metrics = WeekLayoutMetrics(totalWidth: proxy.size.width)
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                        hero
                        Section {
                            gridCard(metrics)
                                .padding(.horizontal, WeekLayoutMetrics.pagePadding)
                                .padding(.bottom, 28)
                        } header: {
                            pinnedHeader(metrics)
                        }
                    }
                }
                .background(Color.appBackground.ignoresSafeArea())
            }
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    // MARK: - Derived data (always from appState.selectedDate)

    private var weekStart: Date {
        Calendar.planner.weekStart(for: appState.selectedDate)
    }

    private var weekDays: [Date] {
        WeekOverviewMath.weekDays(forWeekStart: weekStart)
    }

    /// SwiftData can briefly keep a deleted model in a `@Query` array after
    /// its context lets go of it; touching such a model's stored properties
    /// traps. Drop those stale references before mapping or building.
    private var liveTasks: [PlannerTask] {
        tasks.filter { $0.modelContext != nil && !$0.isDeleted }
    }

    private var livePermanents: [PermanentTask] {
        permanents.filter { $0.modelContext != nil && !$0.isDeleted }
    }

    private var weekBlocks: [WeekBlock] {
        let entries = ScheduleAssembler.weekEntries(
            weekStart: weekStart,
            tasks: liveTasks,
            permanents: livePermanents
        )
        return WeekOverviewMath.sortedBlocks(
            WeekBuilder.blocks(forWeekStarting: weekStart, entries: entries)
        )
    }

    private func shiftWeek(by weeks: Int) {
        // Move the shared anchor instead of keeping a private one, so the
        // week/month tabs stay in sync when the user switches tabs.
        appState.selectedDate = Calendar.planner.day(
            after: appState.selectedDate,
            by: weeks * 7
        )
    }

    // MARK: - Hero

    private var hero: some View {
        let start = weekStart
        let days = weekDays
        let isCurrentWeek = WeekOverviewMath.todayIndex(in: days) != nil
        let weekNumber = Calendar.planner.component(.weekOfYear, from: start)
        let eyebrow = isCurrentWeek ? "本周 · 第 \(weekNumber) 周" : "第 \(weekNumber) 周"

        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Text(PlannerFormat.yearMonth(start))
                            .font(.system(size: 11, weight: .heavy, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(Color.brand)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Capsule(style: .continuous).fill(Color.brandSoft))
                        Text(eyebrow)
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundStyle(Color.secondaryInk)
                            .lineLimit(1)
                    }
                    Text("周总览")
                        .font(.system(size: 30, weight: .heavy, design: .rounded))
                        .foregroundStyle(Color.ink)
                        .fixedSize(horizontal: true, vertical: false)
                }
                Spacer(minLength: 0)
                navigationControls
            }
            .padding(.horizontal, WeekLayoutMetrics.pagePadding)

            HStack(spacing: 6) {
                Image(systemName: "calendar")
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(Color.brand)
                Text(PlannerFormat.weekRangeTitle(start))
                    .font(.system(size: 14.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Color.secondaryInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .padding(.horizontal, WeekLayoutMetrics.pagePadding)

            legend
        }
        .padding(.top, 8)
        .padding(.bottom, 4)
        .background(
            LinearGradient(
                colors: [Color.brand.opacity(0.075), Color.clear],
                startPoint: .top,
                endPoint: .bottom
            )
        )
    }

    private var legend: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text("优先级图例")
                    .font(.system(size: 10.5, weight: .heavy, design: .rounded))
                    .foregroundStyle(Color.secondaryInk)
                Spacer(minLength: 6)
                Text("点按色块或日期进入当日")
                    .font(.system(size: 10.5, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.secondaryInk.opacity(0.85))
                    .lineLimit(1)
            }
            .padding(.horizontal, WeekLayoutMetrics.pagePadding)

            // 8pt side padding (instead of 16) lets all five priorities fit on
            // a 390pt-wide iPhone; narrower phones can scroll the legend.
            PriorityLegendView()
                .padding(.horizontal, 8)
        }
    }

    private var navigationControls: some View {
        HStack(spacing: 4) {
            roundNavigationButton(systemName: "chevron.left", label: "上一周") {
                shiftWeek(by: -1)
            }
            Button {
                appState.goToToday()
            } label: {
                Text("今天")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.brand)
                    .padding(.horizontal, 12)
                    .frame(height: 36)
                    .background(Capsule(style: .continuous).fill(Color.brandSoft))
                    .overlay(
                        Capsule(style: .continuous)
                            .stroke(Color.brand.opacity(0.22), lineWidth: 1)
                    )
                    .frame(height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(SoftPressButtonStyle())
            .accessibilityLabel("回到今天")
            roundNavigationButton(systemName: "chevron.right", label: "下一周") {
                shiftWeek(by: 1)
            }
        }
    }

    /// 36pt visual circle (matching DayView) inside a 44pt hit target.
    private func roundNavigationButton(
        systemName: String,
        label: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(Color.ink)
                .frame(width: 36, height: 36)
                .background(Circle().fill(Color.surface))
                .overlay(Circle().stroke(Color.hairline, lineWidth: 1))
                .shadow(color: Color.black.opacity(0.04), radius: 4, x: 0, y: 2)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(SoftPressButtonStyle())
        .accessibilityLabel(label)
    }

    // MARK: - Pinned weekday header

    private func pinnedHeader(_ metrics: WeekLayoutMetrics) -> some View {
        let days = weekDays
        let today = Date()
        let selected = appState.selectedDate

        return HStack(spacing: 0) {
            Color.clear
                .frame(width: metrics.gridLeading, height: 1)
            ForEach(days.indices, id: \.self) { index in
                dayHeaderButton(
                    day: days[index],
                    width: metrics.columnWidth,
                    isToday: Calendar.planner.isDate(days[index], inSameDayAs: today),
                    isSelected: Calendar.planner.isDate(days[index], inSameDayAs: selected)
                )
            }
            Color.clear
                .frame(width: metrics.cardInset, height: 1)
        }
        .padding(.vertical, 7)
        .frame(width: metrics.cardWidth)
        .paperSurface(cornerRadius: 15, fill: .surface, stroke: .hairline)
        .padding(.horizontal, WeekLayoutMetrics.pagePadding)
        .padding(.top, 8)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity)
        .background(Color.appBackground)
    }

    private func dayHeaderButton(
        day: Date,
        width: CGFloat,
        isToday: Bool,
        isSelected: Bool
    ) -> some View {
        Button {
            appState.selectDay(day)
        } label: {
            VStack(spacing: 2) {
                Text(PlannerFormat.weekdayShort(day))
                    .font(.system(size: 11, weight: isToday ? .heavy : .semibold, design: .rounded))
                    .foregroundStyle(isToday ? Color.brand : Color.secondaryInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                ZStack {
                    if isToday {
                        Circle()
                            .fill(Color.brand)
                            .frame(width: 28, height: 28)
                            .shadow(color: Color.brand.opacity(0.30), radius: 4, x: 0, y: 2)
                    } else if isSelected {
                        Circle()
                            .fill(Color.brandSoft)
                            .frame(width: 28, height: 28)
                            .overlay(Circle().stroke(Color.brand.opacity(0.38), lineWidth: 1))
                    }
                    Text(PlannerFormat.dayNumber(day))
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(todayNumberColor(isToday: isToday, isSelected: isSelected))
                }
                .frame(width: 28, height: 28)
            }
            .frame(width: width, height: WeekLayoutMetrics.headerHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(SoftPressButtonStyle())
        .accessibilityLabel(WeekOverviewMath.dayAccessibilityLabel(day, isToday: isToday))
        .accessibilityHint("打开当天日视图")
    }

    private func todayNumberColor(isToday: Bool, isSelected: Bool) -> Color {
        if isToday {
            // The dark-mode brand is a light terracotta; dark ink keeps the
            // date number legible on it. Light mode uses white.
            return colorScheme == .dark ? Color.appBackground : Color.white
        }
        return isSelected ? Color.brand : Color.ink
    }

    // MARK: - Hourly grid card

    private func gridCard(_ metrics: WeekLayoutMetrics) -> some View {
        let days = weekDays
        let blocks = weekBlocks
        let todayIndex = WeekOverviewMath.todayIndex(in: days)
        let cardShape = RoundedRectangle(cornerRadius: AppMetrics.cardRadius, style: .continuous)

        return ZStack(alignment: .topLeading) {
            gridBackground(metrics, todayIndex: todayIndex)
            gridTapColumns(metrics, days: days)
            blockLayer(metrics, blocks: blocks, days: days)
        }
        .frame(width: metrics.cardWidth, height: metrics.gridHeight, alignment: .topLeading)
        .clipShape(cardShape)
        .background(
            cardShape
                .fill(Color.surface)
                .shadow(color: Color.black.opacity(0.055), radius: 12, x: 0, y: 5)
        )
        .overlay(
            cardShape
                .stroke(Color.hairline, lineWidth: 1)
        )
        .overlay(alignment: .top) {
            if blocks.isEmpty {
                emptyHint
                    .padding(.top, 64)
            }
        }
    }

    /// 24 hour lines, seven day separators, the optional today wash and the
    /// every-three-hours gutter labels. Purely decorative for VoiceOver.
    private func gridBackground(_ metrics: WeekLayoutMetrics, todayIndex: Int?) -> some View {
        ZStack(alignment: .topLeading) {
            if let todayIndex = todayIndex {
                Rectangle()
                    .fill(Color.brand.opacity(0.06))
                    .frame(width: metrics.columnWidth, height: metrics.gridHeight)
                    .offset(x: metrics.gridLeading + CGFloat(todayIndex) * metrics.columnWidth)
            }

            ForEach(0..<WeekLayoutMetrics.hourCount, id: \.self) { hour in
                Rectangle()
                    .fill(hour % 3 == 0 ? Color.hairline : Color.hairline.opacity(0.5))
                    .frame(width: metrics.gridWidth, height: hour % 3 == 0 ? 0.8 : 0.6)
                    .offset(x: metrics.gridLeading, y: CGFloat(hour) * WeekLayoutMetrics.hourHeight)
            }

            ForEach(0...7, id: \.self) { boundary in
                Rectangle()
                    .fill(Color.hairline.opacity(boundary == 0 || boundary == 7 ? 0.9 : 0.7))
                    .frame(width: 0.7, height: metrics.gridHeight)
                    .offset(
                        x: metrics.gridLeading
                            + CGFloat(boundary) * metrics.columnWidth
                            - 0.35
                    )
            }

            ForEach(WeekOverviewMath.labelledHours, id: \.self) { hour in
                Text(PlannerFormat.hourLabel(hour))
                    .font(.system(size: 9, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Color.secondaryInk.opacity(0.9))
                    .frame(width: metrics.gutterWidth - 7, height: 12, alignment: .trailing)
                    .offset(
                        x: metrics.cardInset,
                        y: CGFloat(hour) * WeekLayoutMetrics.hourHeight + 3
                    )
            }
        }
        .frame(width: metrics.cardWidth, height: metrics.gridHeight, alignment: .topLeading)
        .accessibilityHidden(true)
    }

    /// Invisible full-column buttons: tapping an empty hour cell opens that day.
    /// They sit above the grid lines but below the coloured blocks.
    private func gridTapColumns(_ metrics: WeekLayoutMetrics, days: [Date]) -> some View {
        ForEach(days.indices, id: \.self) { index in
            Button {
                appState.selectDay(days[index])
            } label: {
                Color.clear
                    .frame(width: metrics.columnWidth, height: metrics.gridHeight)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .offset(x: metrics.gridLeading + CGFloat(index) * metrics.columnWidth)
            .accessibilityLabel(
                "\(WeekOverviewMath.dayAccessibilityLabel(days[index], isToday: Calendar.planner.isDate(days[index], inSameDayAs: Date())))，时间网格"
            )
            .accessibilityHint("打开当天日视图")
        }
    }

    private func blockLayer(
        _ metrics: WeekLayoutMetrics,
        blocks: [WeekBlock],
        days: [Date]
    ) -> some View {
        ForEach(blocks) { block in
            let layout = WeekOverviewMath.blockLayout(for: block, metrics: metrics)
            let day = blockDay(block, days: days)
            WeekBlockChip(block: block, day: day, layout: layout) {
                appState.selectDay(day)
            }
        }
    }

    private func blockDay(_ block: WeekBlock, days: [Date]) -> Date {
        guard days.indices.contains(block.dayIndex) else { return weekStart }
        return days[block.dayIndex]
    }

    private var emptyHint: some View {
        HStack(spacing: 6) {
            Image(systemName: "calendar.badge.plus")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color.brand)
            Text("本周暂无定时任务 · 点按任意日期开始安排")
                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                .foregroundStyle(Color.secondaryInk)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            Capsule(style: .continuous)
                .fill(Color.surfaceRaised)
                .shadow(color: Color.black.opacity(0.06), radius: 6, x: 0, y: 2)
        )
        .overlay(
            Capsule(style: .continuous)
                .stroke(Color.hairline, lineWidth: 1)
        )
        .padding(.horizontal, 16)
        .allowsHitTesting(false)
    }
}
