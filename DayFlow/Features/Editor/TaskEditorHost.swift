import SwiftUI

/// Routes used by `DayView` (or any other presenter) to open the task editor.
/// The `id` is stable for a given target so `.sheet(item:)` can identify it.
enum TaskEditorRoute: Identifiable {
    case newScheduled(date: Date, priority: Int)
    case newPermanent
    case editScheduled(PlannerTask)
    case editPermanent(PermanentTask)

    var id: String {
        switch self {
        case .newScheduled(let date, let priority):
            let day = Calendar.planner.dayStart(for: date)
            let safePriority = min(max(priority, 1), 5)
            return "new-scheduled-\(PlannerFormat.isoDay(from: day))-p\(safePriority)"
        case .newPermanent:
            return "new-permanent"
        case .editScheduled(let task):
            // Use the object identity rather than `task.id`: after a SwiftData
            // delete, SwiftUI can briefly evaluate `.sheet(item:)` while the
            // route still holds the invalidated model, and reading any model
            // attribute at that moment is unsafe. Object identity stays stable
            // for the lifetime of the route's strong reference.
            return "edit-scheduled-\(ObjectIdentifier(task))"
        case .editPermanent(let task):
            return "edit-permanent-\(ObjectIdentifier(task))"
        }
    }
}

/// Pure mapping from routes and persisted models into the editor's value
/// buffer. All default-value rules from the product requirements live here so
/// they are easy to inspect and reuse.
enum TaskEditorDraftFactory {
    /// Default start hour for a newly scheduled task: the next whole hour when
    /// the chosen day is today (clamped to 8…23), otherwise 09:00.
    static func defaultStartHour(
        for day: Date,
        now: Date = Date(),
        calendar: Calendar = .planner
    ) -> Int {
        if calendar.isDate(day, inSameDayAs: now) {
            let currentHour = calendar.component(.hour, from: now)
            return min(max(currentHour + 1, 8), 23)
        }
        return 9
    }

    static func newScheduledDraft(
        date: Date,
        priority: Int,
        now: Date = Date(),
        calendar: Calendar = .planner,
        defaultLeadMinutes: Int = SettingsKeys.defaultReminderValue()
    ) -> TaskDraft {
        let day = calendar.dayStart(for: date)
        let startHour = defaultStartHour(for: day, now: now, calendar: calendar)
        let safePriority = min(max(priority, 1), 5)
        let safeLead = min(max(defaultLeadMinutes, 0), 10080)
        return TaskDraft(
            kind: .scheduled,
            title: "",
            details: "",
            date: day,
            startHour: startHour,
            endHour: min(24, startHour + 1),
            hasTime: true,
            priority: safePriority,
            tagIDs: [],
            isRecurring: false,
            recurrenceIntervalDays: RecurrenceInterval.daily.rawValue,
            recurrenceEndDate: nil,
            reminderEnabled: true,
            reminderLeadMinutes: safeLead
        )
    }

    /// New permanent tasks are timeless and have reminders off by default; the
    /// editor lets the user opt into a daily time range and reminders.
    /// `referenceDate` is only used by the calendar-slot picker, since permanent
    /// tasks themselves are not stored with a date.
    static func newPermanentDraft(
        referenceDate: Date = Date(),
        calendar: Calendar = .planner,
        defaultLeadMinutes: Int = SettingsKeys.defaultReminderValue()
    ) -> TaskDraft {
        return TaskDraft(
            kind: .permanent,
            title: "",
            details: "",
            date: calendar.dayStart(for: referenceDate),
            startHour: 9,
            endHour: 10,
            hasTime: false,
            priority: 3,
            tagIDs: [],
            isRecurring: false,
            recurrenceIntervalDays: RecurrenceInterval.daily.rawValue,
            recurrenceEndDate: nil,
            reminderEnabled: false,
            reminderLeadMinutes: min(max(defaultLeadMinutes, 0), 10080)
        )
    }

    static func editScheduledDraft(
        _ task: PlannerTask,
        calendar: Calendar = .planner
    ) -> TaskDraft {
        let startHour = min(max(task.startHour, 0), 23)
        let endHour = min(max(task.endHour, startHour + 1), 24)
        let isRecurring = task.recurrenceIntervalDays > 0
        let interval = RecurrenceInterval.isValid(task.recurrenceIntervalDays)
            ? task.recurrenceIntervalDays
            : RecurrenceInterval.daily.rawValue

        let date = calendar.dayStart(for: task.date)
        let recurrenceEndDate: Date?
        if isRecurring, let rawEnd = task.recurrenceEndDate {
            recurrenceEndDate = max(calendar.dayStart(for: rawEnd), date)
        } else {
            recurrenceEndDate = nil
        }

        return TaskDraft(
            id: task.id,
            kind: .scheduled,
            title: task.title,
            details: task.details,
            date: date,
            startHour: startHour,
            endHour: endHour,
            hasTime: true,
            priority: min(max(task.priority, 1), 5),
            tagIDs: sortedTagIDs(from: task.tagIDs),
            isRecurring: isRecurring,
            recurrenceIntervalDays: interval,
            recurrenceEndDate: recurrenceEndDate,
            reminderEnabled: task.reminderEnabled,
            reminderLeadMinutes: min(max(task.reminderLeadMinutes, 0), 10080)
        )
    }

    static func editPermanentDraft(
        _ task: PermanentTask,
        referenceDate: Date = Date(),
        calendar: Calendar = .planner
    ) -> TaskDraft {
        let startHour = min(max(task.startHour ?? 9, 0), 23)
        let endHour = min(max(task.endHour ?? (startHour + 1), startHour + 1), 24)
        let hasTime = task.hasTime
        return TaskDraft(
            id: task.id,
            kind: .permanent,
            title: task.title,
            details: task.details,
            date: calendar.dayStart(for: referenceDate),
            startHour: startHour,
            endHour: endHour,
            hasTime: hasTime,
            priority: min(max(task.priority, 1), 5),
            tagIDs: sortedTagIDs(from: task.tagIDs),
            isRecurring: false,
            recurrenceIntervalDays: RecurrenceInterval.daily.rawValue,
            recurrenceEndDate: nil,
            reminderEnabled: hasTime ? task.reminderEnabled : false,
            reminderLeadMinutes: min(max(task.reminderLeadMinutes, 0), 10080)
        )
    }

    /// Decodes the comma-separated tag IDs stored on a model. Ordering is made
    /// deterministic for editing; unknown / deleted tag UUIDs are retained.
    private static func sortedTagIDs(from raw: String) -> [UUID] {
        TagCodec.decode(raw).sorted { $0.uuidString < $1.uuidString }
    }
}

/// Presents the pure `TaskEditorView` for a route, wires persistence through
/// `TaskRepository`, and dismisses the sheet only after a successful save or
/// delete. The route itself carries no default values; they are computed here.
@MainActor
struct TaskEditorHost: View {
    let route: TaskEditorRoute

    @Environment(TaskRepository.self) private var repository
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    /// Prevents a rapid double-tap on Save/Delete from writing twice while the
    /// sheet is dismissing. Reset only when a save did not go through.
    @State private var isSubmitting = false

    var body: some View {
        Group {
            switch route {
            case .newScheduled(let date, let priority):
                TaskEditorView(
                    draft: TaskEditorDraftFactory.newScheduledDraft(date: date, priority: priority),
                    isKindLocked: false,
                    onSave: { draft in handleSave(draft) }
                )
            case .newPermanent:
                TaskEditorView(
                    draft: TaskEditorDraftFactory.newPermanentDraft(referenceDate: appState.selectedDate),
                    isKindLocked: false,
                    onSave: { draft in handleSave(draft) }
                )
            case .editScheduled(let task):
                // SwiftData can invalidate the model between the delete and the
                // sheet's dismissal animation. Do not read attributes from an
                // invalidated instance while the sheet is on its way out.
                if task.modelContext != nil {
                    TaskEditorView(
                        draft: TaskEditorDraftFactory.editScheduledDraft(task),
                        isKindLocked: true,
                        onSave: { draft in handleSave(draft) },
                        onDelete: { handleDeleteScheduled(task) }
                    )
                } else {
                    Color.appBackground.ignoresSafeArea()
                }
            case .editPermanent(let task):
                if task.modelContext != nil {
                    TaskEditorView(
                        draft: TaskEditorDraftFactory.editPermanentDraft(task, referenceDate: appState.selectedDate),
                        isKindLocked: true,
                        onSave: { draft in handleSave(draft) },
                        onDelete: { handleDeletePermanent(task) }
                    )
                } else {
                    Color.appBackground.ignoresSafeArea()
                }
            }
        }
        .id(route.id)
    }

    // MARK: - Persistence

    @MainActor
    private func handleSave(_ draft: TaskDraft) {
        guard !isSubmitting else { return }
        let normalized = draft.normalized()
        guard normalized.isValid else {
            appState.showToast("请先填写任务标题")
            return
        }

        isSubmitting = true
        let saved: Bool
        switch route {
        case .newScheduled, .newPermanent:
            // A new task may have been switched between scheduled and permanent
            // inside the form; `createTask` persists whichever kind was chosen.
            saved = repository.createTask(from: normalized) != nil
        case .editScheduled(let task):
            saved = normalized.kind == .scheduled
                && repository.updateScheduledTask(task, from: normalized)
        case .editPermanent(let task):
            saved = normalized.kind == .permanent
                && repository.updatePermanentTask(task, from: normalized)
        }

        if saved {
            appState.showToast("已保存")
            dismiss()
        } else {
            isSubmitting = false
            if let error = repository.lastPersistenceError, !error.isEmpty {
                appState.showToast("保存失败：\(error)")
            } else {
                appState.showToast("保存失败，请检查任务内容后重试")
            }
        }
    }

    @MainActor
    private func handleDeleteScheduled(_ task: PlannerTask) {
        guard !isSubmitting else { return }
        isSubmitting = true
        if repository.deleteScheduledTask(task) {
            appState.showToast("已删除")
            dismiss()
        } else {
            isSubmitting = false
            appState.showToast("删除失败，请稍后重试")
        }
    }

    @MainActor
    private func handleDeletePermanent(_ task: PermanentTask) {
        guard !isSubmitting else { return }
        isSubmitting = true
        if repository.deletePermanentTask(task) {
            appState.showToast("已删除")
            dismiss()
        } else {
            isSubmitting = false
            appState.showToast("删除失败，请稍后重试")
        }
    }
}
