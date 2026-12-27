import Foundation
import SwiftData
import SwiftUI

/// The card for one pending, scheduled (dated) task inside a priority lane.
///
/// Completion and editing are handled by two separate `Button`s (never nested
/// buttons); the parent owns the actual model mutation and undo toast.
/// Deleting is exposed through the context menu and forwarded to the caller,
/// which calls `TaskRepository.deleteScheduledTask`.
@MainActor
struct TaskCardView: View {
    let task: PlannerTask
    let tags: [TagDefinition]
    let onToggleComplete: () -> Void
    let onEdit: () -> Void
    var isDropTarget: Bool = false
    var onDelete: (() -> Void)? = nil

    @Environment(\.colorScheme) private var colorScheme

    init(
        task: PlannerTask,
        tags: [TagDefinition],
        onToggleComplete: @escaping () -> Void,
        onEdit: @escaping () -> Void,
        isDropTarget: Bool = false,
        onDelete: (() -> Void)? = nil
    ) {
        self.task = task
        self.tags = tags
        self.onToggleComplete = onToggleComplete
        self.onEdit = onEdit
        self.isDropTarget = isDropTarget
        self.onDelete = onDelete
    }

    // MARK: - Derived content

    private var theme: PriorityTheme {
        PriorityPalette.theme(for: task.priority)
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: DayLaneMetrics.cardRadius, style: .continuous)
    }

    private var displayTitle: String {
        let trimmed = task.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "未命名任务" : trimmed
    }

    private var detailText: String {
        task.details.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Only the tags selected on this task, in catalog order. Resolving again
    /// here keeps the card correct even if a caller passes the full catalog.
    private var selectedTags: [TagDefinition] {
        TagCatalog.definitions(for: task.tagIDSet, in: tags)
    }

    private var hasMeta: Bool {
        task.isRecurring || task.reminderEnabled
    }

    private var reminderText: String {
        task.reminderLeadMinutes <= 0 ? "准点提醒" : "提前 \(task.reminderLeadMinutes) 分"
    }

    private var metaAccessibilityLabel: String {
        var parts: [String] = []
        if task.isRecurring {
            parts.append("重复：\(RecurrenceInterval.title(for: task.recurrenceIntervalDays))")
        }
        if task.reminderEnabled {
            let lead = task.reminderLeadMinutes
            parts.append(lead <= 0 ? "提醒：准点" : "提醒：提前 \(lead) 分钟")
        }
        return parts.joined(separator: "，")
    }

    private var borderColor: Color {
        if isDropTarget { return theme.color }
        return theme.color.opacity(colorScheme == .dark ? 0.44 : 0.2)
    }

    private var completeButtonLabel: String {
        task.isCompleted ? "撤销完成 \(displayTitle)" : "完成 \(displayTitle)"
    }

    private var completeButtonHint: String {
        task.isCompleted ? "恢复为待办" : "标记为已完成"
    }

    private var completionMenuTitle: String {
        task.isCompleted ? "撤销完成" : "标记完成"
    }

    private var completionMenuIcon: String {
        task.isCompleted ? "arrow.uturn.backward.circle" : "checkmark.circle"
    }

    // MARK: - Body

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            titleRow
            if !selectedTags.isEmpty {
                TagsInlineView(tags: selectedTags, limit: 2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .clipped()
            }
            if !detailText.isEmpty {
                Text(detailText)
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(Color.secondaryInk)
                    .lineLimit(2)
                    .truncationMode(.tail)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if hasMeta {
                metaRow
            }
        }
        .padding(12)
        .frame(width: DayLaneMetrics.taskCardWidth, alignment: .topLeading)
        .background(cardBackground)
        .overlay(
            shape.strokeBorder(borderColor, lineWidth: isDropTarget ? 2.5 : 1)
        )
        .scaleEffect(isDropTarget ? 1.02 : 1)
        .animation(.easeOut(duration: 0.15), value: isDropTarget)
        .contextMenu { contextMenuContent }
        .accessibilityElement(children: .contain)
    }

    // MARK: - Rows

    private var header: some View {
        HStack(alignment: .center, spacing: 8) {
            PriorityGem(priority: task.priority, size: 26)
            HStack(spacing: 4) {
                Image(systemName: "clock")
                    .font(.system(size: 10, weight: .semibold))
                    .accessibilityHidden(true)
                Text(PlannerFormat.hourRange(task.startHour, task.endHour))
                    .font(.system(.caption, design: .rounded, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(Color.ink.opacity(0.86))
                    .lineLimit(1)
                    .minimumScaleFactor(0.76)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(
                "时间段 \(PlannerFormat.hourLabel(task.startHour)) 到 \(PlannerFormat.hourLabel(task.endHour))"
            )
            Spacer(minLength: 2)
            completeButton
        }
    }

    private var titleRow: some View {
        HStack(alignment: .top, spacing: 6) {
            Text(displayTitle)
                .font(.system(.subheadline, design: .rounded, weight: .semibold))
                .foregroundStyle(Color.ink)
                .lineLimit(3)
                .truncationMode(.tail)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            editButton
        }
    }

    private var metaRow: some View {
        HStack(spacing: 5) {
            if task.isRecurring {
                Image(systemName: "repeat")
                    .font(.system(size: 9, weight: .bold))
                Text(RecurrenceInterval.title(for: task.recurrenceIntervalDays))
                    .lineLimit(1)
            }
            if task.isRecurring && task.reminderEnabled {
                Text("·")
                    .foregroundStyle(Color.tertiaryInk)
            }
            if task.reminderEnabled {
                Image(systemName: "bell")
                    .font(.system(size: 9, weight: .bold))
                Text(reminderText)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
        .foregroundStyle(Color.secondaryInk)
        .minimumScaleFactor(0.8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(metaAccessibilityLabel)
    }

    // MARK: - Buttons

    private var completeButton: some View {
        Button(action: onToggleComplete) {
            Image(systemName: task.isCompleted ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(task.isCompleted ? Color.success : Color.secondaryInk)
                .frame(width: 30, height: 30)
                .background(Circle().fill(Color.surface.opacity(0.86)))
                .overlay(Circle().stroke(theme.color.opacity(0.3), lineWidth: 1))
                .frame(width: 32, height: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(SoftPressButtonStyle())
        .accessibilityLabel(completeButtonLabel)
        .accessibilityHint(completeButtonHint)
    }

    private var editButton: some View {
        Button(action: onEdit) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.surface.opacity(0.84))
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(Color.hairline, lineWidth: 1)
                Image(systemName: "pencil")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Color.secondaryInk)
            }
            .frame(width: 28, height: 28)
            .frame(width: 32, height: 32)
            .contentShape(Rectangle())
        }
        .buttonStyle(SoftPressButtonStyle())
        .accessibilityLabel("编辑任务 \(displayTitle)")
    }

    // MARK: - Chrome

    private var cardBackground: some View {
        ZStack {
            shape.fill(Color.surface)
            shape.fill(
                LinearGradient(
                    colors: [theme.softColor.opacity(colorScheme == .dark ? 0.42 : 0.72), Color.clear],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            if isDropTarget {
                shape.fill(Color.white.opacity(colorScheme == .dark ? 0.08 : 0.24))
            }
        }
        .shadow(
            color: isDropTarget
                ? theme.color.opacity(0.34)
                : Color.black.opacity(colorScheme == .dark ? 0.3 : 0.07),
            radius: isDropTarget ? 13 : 8,
            x: 0,
            y: isDropTarget ? 4 : 3
        )
    }

    // MARK: - Context menu

    @ViewBuilder
    private var contextMenuContent: some View {
        Button {
            onEdit()
        } label: {
            Label("编辑", systemImage: "pencil")
        }
        Button {
            onToggleComplete()
        } label: {
            Label(completionMenuTitle, systemImage: completionMenuIcon)
        }
        if let deleteAction = onDelete {
            Divider()
            Button(role: .destructive) {
                deleteAction()
            } label: {
                Label("删除", systemImage: "trash")
            }
        }
    }
}

/// The card for one pending permanent task (one that repeats every day and is
/// hidden only for the day it was completed). Like `TaskCardView`, completion
/// and editing are separate buttons wired to parent callbacks; deletion is
/// forwarded to the caller for `TaskRepository.deletePermanentTask`.
@MainActor
struct PermanentTaskCardView: View {
    let task: PermanentTask
    let tags: [TagDefinition]
    let onToggleComplete: () -> Void
    let onEdit: () -> Void
    var isDropTarget: Bool = false
    var onDelete: (() -> Void)? = nil

    @Environment(\.colorScheme) private var colorScheme

    init(
        task: PermanentTask,
        tags: [TagDefinition],
        onToggleComplete: @escaping () -> Void,
        onEdit: @escaping () -> Void,
        isDropTarget: Bool = false,
        onDelete: (() -> Void)? = nil
    ) {
        self.task = task
        self.tags = tags
        self.onToggleComplete = onToggleComplete
        self.onEdit = onEdit
        self.isDropTarget = isDropTarget
        self.onDelete = onDelete
    }

    // MARK: - Derived content

    private var theme: PriorityTheme {
        PriorityPalette.theme(for: task.priority)
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: DayLaneMetrics.cardRadius, style: .continuous)
    }

    private var displayTitle: String {
        let trimmed = task.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "未命名任务" : trimmed
    }

    private var detailText: String {
        task.details.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var selectedTags: [TagDefinition] {
        TagCatalog.definitions(for: task.tagIDSet, in: tags)
    }

    /// Both hours exist only when `hasTime` is true; guard anyway so a damaged
    /// model cannot produce an invalid range.
    private var timeRange: (start: Int, end: Int)? {
        guard task.hasTime,
              let start = task.startHour,
              let end = task.endHour,
              end > start
        else { return nil }
        return (start, end)
    }

    private var borderColor: Color {
        if isDropTarget { return theme.color }
        return theme.color.opacity(colorScheme == .dark ? 0.44 : 0.2)
    }

    // MARK: - Body

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            titleRow
            if !selectedTags.isEmpty {
                TagsInlineView(tags: selectedTags, limit: 2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .clipped()
            }
            if !detailText.isEmpty {
                Text(detailText)
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(Color.secondaryInk)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .multilineTextAlignment(.leading)
            }
        }
        .padding(12)
        .frame(width: DayLaneMetrics.taskCardWidth, alignment: .topLeading)
        .background(cardBackground)
        .overlay(
            shape.strokeBorder(borderColor, lineWidth: isDropTarget ? 2.5 : 1)
        )
        .scaleEffect(isDropTarget ? 1.02 : 1)
        .animation(.easeOut(duration: 0.15), value: isDropTarget)
        .contextMenu { contextMenuContent }
        .accessibilityElement(children: .contain)
    }

    // MARK: - Rows

    private var header: some View {
        HStack(alignment: .center, spacing: 8) {
            PriorityGem(priority: task.priority, size: 26)
            Group {
                if let range = timeRange {
                    HStack(spacing: 4) {
                        Image(systemName: "clock")
                            .font(.system(size: 10, weight: .semibold))
                            .accessibilityHidden(true)
                        Text(PlannerFormat.hourRange(range.start, range.end))
                            .font(.system(.caption, design: .rounded, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(Color.ink.opacity(0.86))
                            .lineLimit(1)
                            .minimumScaleFactor(0.76)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(
                        "时间段 \(PlannerFormat.hourLabel(range.start)) 到 \(PlannerFormat.hourLabel(range.end))"
                    )
                } else {
                    HStack(spacing: 4) {
                        Image(systemName: "pin")
                            .font(.system(size: 9, weight: .semibold))
                            .accessibilityHidden(true)
                        Text("每天")
                            .font(.system(.caption, design: .rounded, weight: .semibold))
                            .foregroundStyle(Color.ink.opacity(0.74))
                            .lineLimit(1)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("每天出现，不限定时间")
                }
            }
            Spacer(minLength: 2)
            completeButton
        }
    }

    private var titleRow: some View {
        HStack(alignment: .top, spacing: 6) {
            Text(displayTitle)
                .font(.system(.subheadline, design: .rounded, weight: .semibold))
                .foregroundStyle(Color.ink)
                .lineLimit(2)
                .truncationMode(.tail)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            editButton
        }
    }

    // MARK: - Buttons

    private var completeButton: some View {
        Button(action: onToggleComplete) {
            Image(systemName: "circle")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(Color.secondaryInk)
                .frame(width: 30, height: 30)
                .background(Circle().fill(Color.surface.opacity(0.86)))
                .overlay(Circle().stroke(theme.color.opacity(0.3), lineWidth: 1))
                .frame(width: 32, height: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(SoftPressButtonStyle())
        .accessibilityLabel("完成常驻任务 \(displayTitle)")
        .accessibilityHint("标记当天已完成；其他日期仍会显示")
    }

    private var editButton: some View {
        Button(action: onEdit) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.surface.opacity(0.84))
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(Color.hairline, lineWidth: 1)
                Image(systemName: "pencil")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Color.secondaryInk)
            }
            .frame(width: 28, height: 28)
            .frame(width: 32, height: 32)
            .contentShape(Rectangle())
        }
        .buttonStyle(SoftPressButtonStyle())
        .accessibilityLabel("编辑常驻任务 \(displayTitle)")
    }

    // MARK: - Chrome

    private var cardBackground: some View {
        ZStack {
            shape.fill(Color.surface)
            shape.fill(
                LinearGradient(
                    colors: [theme.softColor.opacity(colorScheme == .dark ? 0.42 : 0.72), Color.clear],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            if isDropTarget {
                shape.fill(Color.white.opacity(colorScheme == .dark ? 0.08 : 0.24))
            }
        }
        .shadow(
            color: isDropTarget
                ? theme.color.opacity(0.34)
                : Color.black.opacity(colorScheme == .dark ? 0.3 : 0.07),
            radius: isDropTarget ? 13 : 8,
            x: 0,
            y: isDropTarget ? 4 : 3
        )
    }

    // MARK: - Context menu

    @ViewBuilder
    private var contextMenuContent: some View {
        Button {
            onEdit()
        } label: {
            Label("编辑", systemImage: "pencil")
        }
        Button {
            onToggleComplete()
        } label: {
            Label("标记完成", systemImage: "checkmark.circle")
        }
        if let deleteAction = onDelete {
            Divider()
            Button(role: .destructive) {
                deleteAction()
            } label: {
                Label("删除", systemImage: "trash")
            }
        }
    }
}
