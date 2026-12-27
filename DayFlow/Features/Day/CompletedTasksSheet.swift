import SwiftData
import SwiftUI

/// Completed tasks are hidden from the day surfaces by design. This sheet is
/// the escape hatch for reviewing/restoring them without weakening that rule.
@MainActor
struct CompletedTasksSheet: View {
    let date: Date

    @Environment(\.dismiss) private var dismiss
    @Environment(TaskRepository.self) private var repository
    @Query private var tasks: [PlannerTask]
    @Query private var permanentTasks: [PermanentTask]
    @Query private var customTags: [PlannerTag]

    private var calendar: Calendar { .planner }

    private var day: Date {
        calendar.dayStart(for: date)
    }

    private var liveTagDefinitions: [TagDefinition] {
        TagCatalog.all(custom: customTags.filter { $0.modelContext != nil && !$0.isDeleted })
    }

    private var completedScheduled: [PlannerTask] {
        tasks
            .filter {
                $0.modelContext != nil && !$0.isDeleted
                    && $0.isCompleted
                    && calendar.isDate($0.date, inSameDayAs: day)
            }
            .sorted { lhs, rhs in
                let left = lhs.completedAt ?? lhs.updatedAt
                let right = rhs.completedAt ?? rhs.updatedAt
                if left != right { return left > right }
                return lhs.id.uuidString < rhs.id.uuidString
            }
    }

    private var completedPermanent: [PermanentTask] {
        permanentTasks
            .filter {
                $0.modelContext != nil && !$0.isDeleted
                    && $0.isCompleted(on: day, calendar: calendar)
            }
            .sorted { lhs, rhs in
                if lhs.priority != rhs.priority { return lhs.priority > rhs.priority }
                if lhs.sortOrder != rhs.sortOrder { return lhs.sortOrder < rhs.sortOrder }
                return lhs.id.uuidString < rhs.id.uuidString
            }
    }

    private var hasCompletedTasks: Bool {
        !completedScheduled.isEmpty || !completedPermanent.isEmpty
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("完成的任务不会出现在日视图与时间轴。你可以在这里恢复本次任务；重复任务已经生成的下一次不会被删除。")
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(Color.secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)

                    if !hasCompletedTasks {
                        emptyState
                    } else {
                        if !completedScheduled.isEmpty {
                            completedSectionTitle("定时任务", count: completedScheduled.count)
                            ForEach(completedScheduled) { task in
                                completedScheduledRow(task)
                            }
                        }
                        if !completedPermanent.isEmpty {
                            completedSectionTitle("常驻任务", count: completedPermanent.count)
                            ForEach(completedPermanent) { task in
                                completedPermanentRow(task)
                            }
                        }
                    }
                }
                .padding(.horizontal, AppMetrics.pagePadding)
                .padding(.top, 10)
                .padding(.bottom, 30)
            }
            .background(Color.appBackground.ignoresSafeArea())
            .navigationTitle("已完成 · \(PlannerFormat.fullDay(day, calendar: calendar))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color.appBackground, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                        .fontWeight(.semibold)
                        .foregroundStyle(Color.brand)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(Color.brandSoft)
                    .frame(width: 64, height: 64)
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(Color.brand)
            }
            Text("这一天还没有已完成的任务")
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .foregroundStyle(Color.ink)
            Text("回到日视图，勾选任务左侧的圆圈即可完成。")
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .foregroundStyle(Color.secondaryInk)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 36)
        .paperSurface(cornerRadius: 22)
    }

    private func completedSectionTitle(_ title: String, count: Int) -> some View {
        HStack(spacing: 7) {
            Text(title)
                .font(.system(size: 14, weight: .heavy, design: .rounded))
                .foregroundStyle(Color.ink)
            Text("\(count)")
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundStyle(Color.secondaryInk)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(Capsule().fill(Color.surface))
            Spacer(minLength: 0)
        }
        .padding(.top, 2)
    }

    private func completedScheduledRow(_ task: PlannerTask) -> some View {
        let tags = resolvedTags(for: task.tagIDSet)
        return HStack(alignment: .top, spacing: 11) {
            PriorityGem(priority: task.priority, size: 30)
            VStack(alignment: .leading, spacing: 5) {
                Text(task.title)
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.ink)
                    .multilineTextAlignment(.leading)
                HStack(spacing: 5) {
                    Image(systemName: "clock")
                    Text(PlannerFormat.hourRange(task.startHour, task.endHour))
                    if task.recurrenceIntervalDays > 0 {
                        Text("·")
                        Image(systemName: "arrow.triangle.2.circlepath")
                        Text(RecurrenceInterval.title(for: task.recurrenceIntervalDays))
                    }
                }
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(Color.secondaryInk)
                if !tags.isEmpty {
                    TagsInlineView(tags: tags, limit: 3)
                }
            }
            Spacer(minLength: 6)
            Button("恢复") {
                _ = withAnimation(.snappy(duration: 0.24)) {
                    repository.setCompleted(task, completed: false, on: day)
                }
            }
            .font(.system(size: 12, weight: .bold, design: .rounded))
            .foregroundStyle(Color.brand)
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .background(Capsule(style: .continuous).fill(Color.brandSoft))
            .buttonStyle(.plain)
            .accessibilityLabel("恢复任务 \(task.title)")
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .paperSurface(cornerRadius: 18)
    }

    private func completedPermanentRow(_ task: PermanentTask) -> some View {
        let tags = resolvedTags(for: task.tagIDSet)
        return HStack(alignment: .top, spacing: 11) {
            PriorityGem(priority: task.priority, size: 30)
            VStack(alignment: .leading, spacing: 5) {
                Text(task.title)
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.ink)
                    .multilineTextAlignment(.leading)
                HStack(spacing: 5) {
                    Image(systemName: "repeat")
                    Text("常驻 · 当日已完成")
                    if task.hasTime {
                        Text("·")
                        Text(PlannerFormat.hourRange(task.startHour ?? 0, task.endHour ?? 0))
                    }
                }
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(Color.secondaryInk)
                if !tags.isEmpty {
                    TagsInlineView(tags: tags, limit: 3)
                }
            }
            Spacer(minLength: 6)
            Button("恢复") {
                _ = withAnimation(.snappy(duration: 0.24)) {
                    repository.setCompleted(task, completed: false, on: day)
                }
            }
            .font(.system(size: 12, weight: .bold, design: .rounded))
            .foregroundStyle(Color.brand)
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .background(Capsule(style: .continuous).fill(Color.brandSoft))
            .buttonStyle(.plain)
            .accessibilityLabel("恢复常驻任务 \(task.title)")
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .paperSurface(cornerRadius: 18)
    }

    private func resolvedTags(for ids: Set<UUID>) -> [TagDefinition] {
        liveTagDefinitions.filter { ids.contains($0.id) }
    }
}
