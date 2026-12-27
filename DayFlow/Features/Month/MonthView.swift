import Foundation
import SwiftData
import SwiftUI

/// The monthly overview: a five- or six-row, Monday-first calendar whose
/// cells show only the date number and that day's task total. Totals come
/// from `MonthCounts`; every tap routes through `AppState.selectDay(_:)`.
@MainActor
struct MonthView: View {
    @Environment(AppState.self) private var appState
    @Query private var tasks: [PlannerTask]
    @Query private var permanents: [PermanentTask]

    var body: some View {
        NavigationStack {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    hero
                    monthCard
                    footer
                }
                .padding(.bottom, 28)
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .background(Color.appBackground.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    // MARK: - Derived data (always from appState.selectedDate)

    private var monthStart: Date {
        Calendar.planner.monthStart(for: appState.selectedDate)
    }

    /// SwiftData can briefly keep a deleted model in a `@Query` array after
    /// its context lets go of it; touching such a model's stored properties
    /// traps. Drop those stale references before mapping into value snapshots.
    private var liveTasks: [PlannerTask] {
        tasks.filter { $0.modelContext != nil && !$0.isDeleted }
    }

    private var livePermanents: [PermanentTask] {
        permanents.filter { $0.modelContext != nil && !$0.isDeleted }
    }

    private var monthCounts: [Date: Int] {
        MonthCounts.counts(
            forMonthContaining: monthStart,
            scheduledEntries: liveTasks.map(ScheduleEntry.init(task:)),
            permanentCount: livePermanents.count
        )
    }

    private var gridModel: MonthGridModel {
        MonthGridBuilder.build(
            monthStart: monthStart,
            counts: monthCounts,
            selectedDate: appState.selectedDate,
            today: Date()
        )
    }

    private func shiftMonth(by months: Int) {
        // Move the shared anchor instead of keeping a private one, so the
        // week/month tabs stay in sync when the user switches tabs. The
        // returned value is the first day of the target month.
        appState.selectedDate = Calendar.planner.month(
            after: appState.selectedDate,
            by: months
        )
    }

    // MARK: - Hero

    private var hero: some View {
        let anchor = appState.selectedDate
        let start = monthStart
        let isCurrentMonth = Calendar.planner.isDate(anchor, equalTo: Date(), toGranularity: .month)
        let dayCount = Calendar.planner.range(of: .day, in: .month, for: start)?.count ?? 0
        let eyebrow = isCurrentMonth ? "本月 · 共 \(dayCount) 天" : "共 \(dayCount) 天"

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
                    Text("月总览")
                        .font(.system(size: 30, weight: .heavy, design: .rounded))
                        .foregroundStyle(Color.ink)
                        .fixedSize(horizontal: true, vertical: false)
                }
                Spacer(minLength: 0)
                navigationControls
            }
            .padding(.horizontal, AppMetrics.pagePadding)

            HStack(spacing: 6) {
                Image(systemName: "calendar")
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(Color.brand)
                Text(PlannerFormat.monthTitle(anchor))
                    .font(.system(size: 14.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Color.secondaryInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .padding(.horizontal, AppMetrics.pagePadding)
        }
        .padding(.top, 8)
        .padding(.bottom, 2)
        .background(
            LinearGradient(
                colors: [Color.brand.opacity(0.075), Color.clear],
                startPoint: .top,
                endPoint: .bottom
            )
        )
    }

    private var navigationControls: some View {
        HStack(spacing: 4) {
            roundNavigationButton(systemName: "chevron.left", label: "上一月") {
                shiftMonth(by: -1)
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
            roundNavigationButton(systemName: "chevron.right", label: "下一月") {
                shiftMonth(by: 1)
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

    // MARK: - Calendar card

    private var monthCard: some View {
        let model = gridModel

        return VStack(spacing: 0) {
            weekdayHeader(model.weekdaySymbols)
                .padding(.horizontal, MonthOverviewLayout.cardInnerPadding)
                .padding(.top, 12)
                .padding(.bottom, 7)

            Rectangle()
                .fill(Color.hairline.opacity(0.7))
                .frame(height: 0.7)
                .padding(.horizontal, MonthOverviewLayout.cardInnerPadding)

            LazyVGrid(
                columns: MonthOverviewLayout.columns,
                spacing: MonthOverviewLayout.rowSpacing
            ) {
                ForEach(model.cells) { cell in
                    MonthDayCellView(cell: cell, height: MonthOverviewLayout.cellHeight) { date in
                        appState.selectDay(date)
                    }
                }
            }
            .padding(.horizontal, MonthOverviewLayout.cardInnerPadding)
            .padding(.top, 8)
            .padding(.bottom, 12)
        }
        .frame(maxWidth: .infinity)
        .paperSurface(cornerRadius: AppMetrics.cardRadius, fill: .surface, stroke: .hairline)
        .padding(.horizontal, MonthOverviewLayout.pagePadding)
    }

    private func weekdayHeader(_ symbols: [String]) -> some View {
        HStack(spacing: MonthOverviewLayout.columnSpacing) {
            ForEach(symbols.indices, id: \.self) { index in
                Text(symbols[index])
                    .font(.system(size: 11, weight: .heavy, design: .rounded))
                    .foregroundStyle(index >= 5 ? Color.tertiaryInk : Color.secondaryInk)
                    .frame(maxWidth: .infinity)
                    .frame(height: MonthOverviewLayout.weekdayHeaderHeight)
                    .accessibilityHidden(true)
            }
        }
    }

    // MARK: - Footer

    private var footer: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 6) {
                Image(systemName: "info.circle")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Color.brand.opacity(0.85))
                Text("数字为当日任务总数（含已完成与常驻任务）")
                    .font(.system(size: 10.5, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(alignment: .center, spacing: 6) {
                Image(systemName: "hand.tap")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Color.secondaryInk.opacity(0.8))
                Text("点按日期进入当天日视图")
                    .font(.system(size: 10.5, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.secondaryInk.opacity(0.9))
            }
        }
        .padding(.horizontal, AppMetrics.pagePadding + 4)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
