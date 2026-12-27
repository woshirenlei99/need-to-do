import Foundation
import Observation
import SwiftData

@MainActor
@Observable
final class TaskRepository {
    let context: ModelContext
    let notifications: NotificationCoordinator
    private(set) var lastPersistenceError: String?

    private let calendar: Calendar

    init(
        context: ModelContext,
        notifications: NotificationCoordinator,
        calendar: Calendar = .planner
    ) {
        self.context = context
        self.notifications = notifications
        self.calendar = calendar
    }

    // MARK: - Fetching

    func allScheduledTasks() -> [PlannerTask] {
        (try? context.fetch(FetchDescriptor<PlannerTask>())) ?? []
    }

    func allPermanentTasks() -> [PermanentTask] {
        (try? context.fetch(FetchDescriptor<PermanentTask>())) ?? []
    }

    func allCustomTags() -> [PlannerTag] {
        (try? context.fetch(FetchDescriptor<PlannerTag>())) ?? []
    }

    func allTagDefinitions() -> [TagDefinition] {
        TagCatalog.all(custom: allCustomTags())
    }

    /// Pending dated tasks for one day in the exact display order of the five
    /// priority bands: priority 5 → 1, then manual order.
    func pendingScheduledTasks(on date: Date, from tasks: [PlannerTask]? = nil) -> [PlannerTask] {
        let source = tasks ?? allScheduledTasks()
        return source
            .filter { !$0.isCompleted && calendar.isDate($0.date, inSameDayAs: date) }
            .sorted(by: Self.scheduledLaneOrder)
    }

    func laneTasks(
        _ tasks: [PlannerTask],
        priority: Int,
        on date: Date
    ) -> [PlannerTask] {
        tasks
            .filter {
                !$0.isCompleted
                    && $0.priority == priority
                    && calendar.isDate($0.date, inSameDayAs: date)
            }
            .sorted(by: Self.manualSortOrder)
    }

    func sortedPermanentTasks(_ tasks: [PermanentTask]? = nil) -> [PermanentTask] {
        (tasks ?? allPermanentTasks()).sorted(by: Self.permanentOrder)
    }

    private static func manualSortOrder(_ lhs: PlannerTask, _ rhs: PlannerTask) -> Bool {
        if lhs.sortOrder != rhs.sortOrder { return lhs.sortOrder < rhs.sortOrder }
        if lhs.createdAt != rhs.createdAt { return lhs.createdAt < rhs.createdAt }
        return lhs.id.uuidString < rhs.id.uuidString
    }

    private static func scheduledLaneOrder(_ lhs: PlannerTask, _ rhs: PlannerTask) -> Bool {
        if lhs.priority != rhs.priority { return lhs.priority > rhs.priority }
        return manualSortOrder(lhs, rhs)
    }

    private static func permanentOrder(_ lhs: PermanentTask, _ rhs: PermanentTask) -> Bool {
        if lhs.sortOrder != rhs.sortOrder { return lhs.sortOrder < rhs.sortOrder }
        if lhs.createdAt != rhs.createdAt { return lhs.createdAt < rhs.createdAt }
        return lhs.id.uuidString < rhs.id.uuidString
    }

    // MARK: - Creating and editing

    /// Creates a dated or permanent task from the normalized draft. Returns its
    /// UUID, or nil when the title is empty after trimming.
    @discardableResult
    func createTask(from draft: TaskDraft) -> UUID? {
        let normalized = draft.normalized(calendar: calendar)
        guard normalized.isValid else { return nil }
        let now = Date()

        switch normalized.kind {
        case .scheduled:
            let task = PlannerTask()
            task.id = UUID()
            task.title = normalized.title
            task.details = normalized.details
            task.date = normalized.date
            task.startHour = normalized.startHour
            task.endHour = normalized.endHour
            task.priority = normalized.priority
            task.sortOrder = nextSortOrder(
                for: normalized.date,
                priority: normalized.priority,
                excluding: nil
            )
            task.tagIDs = TagCodec.encode(normalized.tagIDs)
            task.isCompleted = false
            task.completedAt = nil
            task.recurrenceIntervalDays = normalized.isRecurring ? normalized.recurrenceIntervalDays : 0
            task.recurrenceEndDate = normalized.isRecurring ? normalized.recurrenceEndDate : nil
            task.seriesID = normalized.isRecurring ? UUID() : nil
            task.generatedFromTaskID = nil
            task.reminderEnabled = normalized.reminderEnabled
            task.reminderLeadMinutes = normalized.reminderLeadMinutes
            task.createdAt = now
            task.updatedAt = now
            context.insert(task)
            guard persist() else { return nil }
            refreshReminders(requestPermission: true)
            return task.id

        case .permanent:
            let task = PermanentTask()
            task.id = UUID()
            task.title = normalized.title
            task.details = normalized.details
            task.priority = normalized.priority
            task.sortOrder = nextPermanentSortOrder(excluding: nil)
            task.tagIDs = TagCodec.encode(normalized.tagIDs)
            task.startHour = normalized.hasTime ? normalized.startHour : nil
            task.endHour = normalized.hasTime ? normalized.endHour : nil
            task.lastCompletedDay = nil
            task.reminderEnabled = normalized.hasTime ? normalized.reminderEnabled : false
            task.reminderLeadMinutes = normalized.reminderLeadMinutes
            task.createdAt = now
            task.updatedAt = now
            context.insert(task)
            guard persist() else { return nil }
            refreshReminders(requestPermission: true)
            return task.id
        }
    }

    @discardableResult
    func updateScheduledTask(_ task: PlannerTask, from draft: TaskDraft) -> Bool {
        let normalized = draft.normalized(calendar: calendar)
        guard normalized.isValid, normalized.kind == .scheduled else { return false }
        let now = Date()
        let movedSection = task.priority != normalized.priority
            || !calendar.isDate(task.date, inSameDayAs: normalized.date)
        if movedSection {
            task.sortOrder = nextSortOrder(
                for: normalized.date,
                priority: normalized.priority,
                excluding: task.id
            )
        }

        task.title = normalized.title
        task.details = normalized.details
        task.date = normalized.date
        task.startHour = normalized.startHour
        task.endHour = normalized.endHour
        task.priority = normalized.priority
        task.tagIDs = TagCodec.encode(normalized.tagIDs)
        task.reminderEnabled = normalized.reminderEnabled
        task.reminderLeadMinutes = normalized.reminderLeadMinutes
        if normalized.isRecurring {
            if task.seriesID == nil { task.seriesID = UUID() }
            task.recurrenceIntervalDays = normalized.recurrenceIntervalDays
            task.recurrenceEndDate = normalized.recurrenceEndDate
        } else {
            task.recurrenceIntervalDays = 0
            task.recurrenceEndDate = nil
            task.seriesID = nil
        }
        task.updatedAt = now
        guard persist() else { return false }
        refreshReminders(requestPermission: true)
        return true
    }

    @discardableResult
    func updatePermanentTask(_ task: PermanentTask, from draft: TaskDraft) -> Bool {
        let normalized = draft.normalized(calendar: calendar)
        guard normalized.isValid, normalized.kind == .permanent else { return false }
        task.title = normalized.title
        task.details = normalized.details
        task.priority = normalized.priority
        task.tagIDs = TagCodec.encode(normalized.tagIDs)
        task.startHour = normalized.hasTime ? normalized.startHour : nil
        task.endHour = normalized.hasTime ? normalized.endHour : nil
        task.reminderEnabled = normalized.hasTime ? normalized.reminderEnabled : false
        task.reminderLeadMinutes = normalized.reminderLeadMinutes
        task.updatedAt = Date()
        guard persist() else { return false }
        refreshReminders(requestPermission: true)
        return true
    }

    @discardableResult
    func deleteScheduledTask(_ task: PlannerTask) -> Bool {
        context.delete(task)
        guard persist() else { return false }
        refreshReminders(requestPermission: false)
        return true
    }

    @discardableResult
    func deletePermanentTask(_ task: PermanentTask) -> Bool {
        context.delete(task)
        guard persist() else { return false }
        refreshReminders(requestPermission: false)
        return true
    }

    // MARK: - Completion and recurrence

    /// Completing a recurring occurrence immediately hides it and creates the
    /// next pending occurrence on its next cadence date. Completion is
    /// idempotent: undo + re-complete cannot create duplicate series entries.
    /// - Returns: `true` when this completion leaves a next occurrence scheduled
    ///   (newly created or already present), so the UI can report the real result.
    @discardableResult
    func setCompleted(
        _ task: PlannerTask,
        completed: Bool,
        on date: Date = Date()
    ) -> Bool {
        let now = Date()
        var nextOccurrenceScheduled = false
        if completed {
            guard !task.isCompleted else { return false }
            task.isCompleted = true
            task.completedAt = now
            if task.recurrenceIntervalDays > 0 {
                nextOccurrenceScheduled = generateNextOccurrenceIfNeeded(for: task, today: now)
            }
        } else {
            task.isCompleted = false
            task.completedAt = nil
        }
        task.updatedAt = now
        guard persist() else { return false }
        refreshReminders(requestPermission: true)
        return nextOccurrenceScheduled
    }

    /// Permanent-task completion is remembered only for the given day. Passing
    /// the selected day makes completion work on past/future day views too.
    func setCompleted(
        _ task: PermanentTask,
        completed: Bool,
        on date: Date = Date()
    ) {
        let day = calendar.dayStart(for: date)
        if completed {
            task.lastCompletedDay = day
        } else if let last = task.lastCompletedDay,
                  calendar.isDate(last, inSameDayAs: day) {
            task.lastCompletedDay = nil
        } else {
            return
        }
        task.updatedAt = Date()
        guard persist() else { return }
        refreshReminders(requestPermission: false)
    }

    /// Identifier-based undo helpers used by the transient toast. They re-fetch
    /// the live model, so tapping Undo after the task was deleted elsewhere is
    /// a harmless no-op instead of reading an invalidated SwiftData instance.
    @discardableResult
    func setScheduledCompletion(taskID: UUID, completed: Bool) -> Bool {
        guard let task = allScheduledTasks().first(where: {
            $0.id == taskID && $0.modelContext != nil && !$0.isDeleted
        }) else { return false }
        setCompleted(task, completed: completed)
        return true
    }

    @discardableResult
    func setPermanentCompletion(
        taskID: UUID,
        completed: Bool,
        on date: Date
    ) -> Bool {
        guard let task = allPermanentTasks().first(where: {
            $0.id == taskID && $0.modelContext != nil && !$0.isDeleted
        }) else { return false }
        setCompleted(task, completed: completed, on: date)
        return true
    }

    @discardableResult
    private func generateNextOccurrenceIfNeeded(
        for task: PlannerTask,
        today: Date
    ) -> Bool {
        guard RecurrenceInterval.isValid(task.recurrenceIntervalDays) else { return false }
        if task.seriesID == nil { task.seriesID = UUID() }
        guard let seriesID = task.seriesID,
              let nextDate = RecurrenceEngine.nextOccurrenceDate(
                after: task.date,
                everyDays: task.recurrenceIntervalDays,
                notBeforeOrOn: today,
                endDate: task.recurrenceEndDate,
                calendar: calendar
              )
        else { return false }

        let alreadyExists = allScheduledTasks().contains { candidate in
            candidate.id != task.id
                && candidate.seriesID == seriesID
                && calendar.isDate(candidate.date, inSameDayAs: nextDate)
        }
        guard !alreadyExists else { return true }

        let next = PlannerTask()
        next.id = UUID()
        next.title = task.title
        next.details = task.details
        next.date = nextDate
        next.startHour = task.startHour
        next.endHour = task.endHour
        next.priority = task.priority
        next.sortOrder = task.sortOrder
        next.tagIDs = task.tagIDs
        next.isCompleted = false
        next.completedAt = nil
        next.recurrenceIntervalDays = task.recurrenceIntervalDays
        next.recurrenceEndDate = task.recurrenceEndDate
        next.seriesID = seriesID
        next.generatedFromTaskID = task.id
        next.reminderEnabled = task.reminderEnabled
        next.reminderLeadMinutes = task.reminderLeadMinutes
        next.createdAt = today
        next.updatedAt = today
        context.insert(next)
        return true
    }

    // MARK: - Drag-and-drop ordering

    /// Moves a dated task before or after another card. If the target card is
    /// in another priority band this also changes the dragged task's priority.
    @discardableResult
    func moveTask(
        _ draggedID: UUID,
        relativeTo targetID: UUID,
        after: Bool,
        on date: Date
    ) -> Bool {
        guard draggedID != targetID else { return false }
        let all = allScheduledTasks()
        guard let dragged = all.first(where: { $0.id == draggedID }),
              let target = all.first(where: { $0.id == targetID }),
              !dragged.isCompleted,
              !target.isCompleted,
              calendar.isDate(dragged.date, inSameDayAs: date),
              calendar.isDate(target.date, inSameDayAs: date)
        else { return false }

        let targetPriority = min(max(target.priority, 1), 5)
        let targetDate = calendar.dayStart(for: target.date)
        var siblings = all.filter {
            $0.id != dragged.id
                && !$0.isCompleted
                && $0.priority == targetPriority
                && calendar.isDate($0.date, inSameDayAs: targetDate)
        }
        siblings.sort(by: Self.manualSortOrder)
        guard let targetIndex = siblings.firstIndex(where: { $0.id == targetID }) else {
            return false
        }

        let insertionIndex = min(max(targetIndex + (after ? 1 : 0), 0), siblings.count)
        siblings.insert(dragged, at: insertionIndex)
        dragged.priority = targetPriority
        dragged.date = targetDate
        renumber(siblings)
        dragged.updatedAt = Date()
        guard persist() else { return false }
        refreshReminders(requestPermission: true)
        return true
    }

    /// Dropping on a band's empty area appends to that priority (or reorders
    /// the task to the end of its current band).
    @discardableResult
    func moveTaskToEnd(_ draggedID: UUID, priority: Int, on date: Date) -> Bool {
        let targetPriority = min(max(priority, 1), 5)
        let targetDate = calendar.dayStart(for: date)
        let all = allScheduledTasks()
        guard let dragged = all.first(where: { $0.id == draggedID }),
              !dragged.isCompleted,
              calendar.isDate(dragged.date, inSameDayAs: targetDate)
        else { return false }

        var siblings = all.filter {
            $0.id != dragged.id
                && !$0.isCompleted
                && $0.priority == targetPriority
                && calendar.isDate($0.date, inSameDayAs: targetDate)
        }
        siblings.sort(by: Self.manualSortOrder)
        siblings.append(dragged)
        dragged.priority = targetPriority
        dragged.date = targetDate
        renumber(siblings)
        dragged.updatedAt = Date()
        guard persist() else { return false }
        refreshReminders(requestPermission: true)
        return true
    }

    @discardableResult
    func movePermanent(_ draggedID: UUID, relativeTo targetID: UUID, after: Bool) -> Bool {
        guard draggedID != targetID else { return false }
        let all = allPermanentTasks()
        guard let dragged = all.first(where: { $0.id == draggedID }),
              let target = all.first(where: { $0.id == targetID })
        else { return false }

        var siblings = all.filter { $0.id != dragged.id }
        siblings.sort(by: Self.permanentOrder)
        guard let targetIndex = siblings.firstIndex(where: { $0.id == targetID }) else {
            return false
        }
        let insertionIndex = min(max(targetIndex + (after ? 1 : 0), 0), siblings.count)
        siblings.insert(dragged, at: insertionIndex)
        renumberPermanent(siblings)
        dragged.updatedAt = Date()
        guard persist() else { return false }
        refreshReminders(requestPermission: false)
        return true
    }

    @discardableResult
    func movePermanentToEnd(_ draggedID: UUID) -> Bool {
        let all = allPermanentTasks()
        guard let dragged = all.first(where: { $0.id == draggedID }) else { return false }
        var siblings = all.filter { $0.id != dragged.id }
        siblings.sort(by: Self.permanentOrder)
        siblings.append(dragged)
        renumberPermanent(siblings)
        dragged.updatedAt = Date()
        guard persist() else { return false }
        refreshReminders(requestPermission: false)
        return true
    }

    // MARK: - Tags

    @discardableResult
    func addCustomTag(name: String, colorHex: String) -> PlannerTag? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let definitions = allTagDefinitions()
        guard TagCatalog.match(name: trimmed, in: definitions) == nil else { return nil }

        let tag = PlannerTag()
        tag.id = UUID()
        tag.name = trimmed
        tag.colorHex = TagCatalog.normalizedHex(colorHex)
        tag.createdAt = Date()
        context.insert(tag)
        guard persist() else { return nil }
        return tag
    }

    /// Removes a custom tag and strips its ID from every task. Built-in tags
    /// are not stored in SwiftData and never reach this method.
    func deleteCustomTag(_ tag: PlannerTag) {
        let removedID = tag.id
        let now = Date()
        for task in allScheduledTasks() {
            var ids = task.tagIDSet
            if ids.remove(removedID) != nil {
                task.tagIDs = TagCodec.encode(ids)
                task.updatedAt = now
            }
        }
        for task in allPermanentTasks() {
            var ids = task.tagIDSet
            if ids.remove(removedID) != nil {
                task.tagIDs = TagCodec.encode(ids)
                task.updatedAt = now
            }
        }
        context.delete(tag)
        _ = persist()
    }

    // MARK: - Reminders and lifecycle

    /// Rebuilds pending local notifications from the current SwiftData store.
    /// When `requestPermission` is true, the system permission prompt can be
    /// shown if this is the first reminder-enabled save.
    func refreshReminders(requestPermission: Bool = false) {
        let scheduled = allScheduledTasks().map { task in
            ScheduledReminderSpec(
                id: task.id,
                title: task.title,
                day: task.date,
                startHour: task.startHour,
                endHour: task.endHour,
                priority: task.priority,
                isCompleted: task.isCompleted,
                reminderEnabled: task.reminderEnabled,
                leadMinutes: task.reminderLeadMinutes
            )
        }
        let permanent = allPermanentTasks().map { task in
            PermanentReminderSpec(
                id: task.id,
                title: task.title,
                priority: task.priority,
                startHour: task.startHour,
                endHour: task.endHour,
                reminderEnabled: task.reminderEnabled,
                leadMinutes: task.reminderLeadMinutes,
                lastCompletedDay: task.lastCompletedDay
            )
        }
        Task { @MainActor in
            await notifications.reconcile(
                scheduled: scheduled,
                permanent: permanent,
                requestAuthorizationIfNeeded: requestPermission
            )
        }
    }

    /// Called when the app opens or returns from the background. SwiftData and
    /// CloudKit handle the data sync automatically; this rebuilds the rolling
    /// notification batch for the new day.
    func handleAppBecameActive() {
        refreshReminders(requestPermission: false)
    }

    // MARK: - Private helpers

    @discardableResult
    private func persist() -> Bool {
        do {
            try context.save()
            lastPersistenceError = nil
            return true
        } catch {
            lastPersistenceError = error.localizedDescription
            context.rollback()
            return false
        }
    }

    private func nextSortOrder(
        for date: Date,
        priority: Int,
        excluding excludedID: UUID?
    ) -> Double {
        let orders = allScheduledTasks()
            .filter {
                $0.id != excludedID
                    && $0.priority == priority
                    && calendar.isDate($0.date, inSameDayAs: date)
            }
            .map(\.sortOrder)
        return (orders.max() ?? -10) + 10
    }

    private func nextPermanentSortOrder(excluding excludedID: UUID?) -> Double {
        let orders = allPermanentTasks()
            .filter { $0.id != excludedID }
            .map(\.sortOrder)
        return (orders.max() ?? -10) + 10
    }

    private func renumber(_ tasks: [PlannerTask]) {
        for (index, task) in tasks.enumerated() {
            let newOrder = Double(index) * 10
            if task.sortOrder != newOrder {
                task.sortOrder = newOrder
            }
        }
    }

    private func renumberPermanent(_ tasks: [PermanentTask]) {
        for (index, task) in tasks.enumerated() {
            let newOrder = Double(index) * 10
            if task.sortOrder != newOrder {
                task.sortOrder = newOrder
            }
        }
    }
}
