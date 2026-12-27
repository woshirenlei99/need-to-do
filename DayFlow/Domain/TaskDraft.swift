import Foundation

enum TaskKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case scheduled
    case permanent

    var id: String { rawValue }

    var title: String {
        switch self {
        case .scheduled: return "定时任务"
        case .permanent: return "常驻任务"
        }
    }
}

enum RecurrenceInterval: Int, CaseIterable, Identifiable, Sendable {
    case daily = 1
    case weekly = 7
    case biweekly = 14
    case halfMonth = 15

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .daily: return "每天"
        case .weekly: return "一周"
        case .biweekly: return "14 天"
        case .halfMonth: return "半个月"
        }
    }

    var detail: String {
        switch self {
        case .daily: return "每 1 天"
        case .weekly: return "每 7 天"
        case .biweekly: return "每 14 天"
        case .halfMonth: return "每 15 天"
        }
    }

    static func isValid(_ days: Int) -> Bool {
        Self(rawValue: days) != nil
    }

    static func title(for days: Int) -> String {
        if days <= 0 { return "不重复" }
        return Self(rawValue: days)?.title ?? "每 \(days) 天"
    }
}

/// A value-type editing buffer shared by manual entry, AI confirmation and the editor.
struct TaskDraft: Identifiable, Equatable, Sendable {
    var id: UUID = UUID()
    var kind: TaskKind = .scheduled
    var title: String = ""
    var details: String = ""
    var date: Date = Date()
    var startHour: Int = 9
    var endHour: Int = 10
    /// Scheduled tasks always have a time. Permanent tasks may be timeless.
    var hasTime: Bool = true
    var priority: Int = 3
    var tagIDs: [UUID] = []
    var isRecurring: Bool = false
    var recurrenceIntervalDays: Int = 1
    var recurrenceEndDate: Date?
    var reminderEnabled: Bool = true
    var reminderLeadMinutes: Int = 5

    init(
        id: UUID = UUID(),
        kind: TaskKind = .scheduled,
        title: String = "",
        details: String = "",
        date: Date = Date(),
        startHour: Int = 9,
        endHour: Int = 10,
        hasTime: Bool = true,
        priority: Int = 3,
        tagIDs: [UUID] = [],
        isRecurring: Bool = false,
        recurrenceIntervalDays: Int = 1,
        recurrenceEndDate: Date? = nil,
        reminderEnabled: Bool = true,
        reminderLeadMinutes: Int = 5
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.details = details
        self.date = date
        self.startHour = startHour
        self.endHour = endHour
        self.hasTime = hasTime
        self.priority = priority
        self.tagIDs = tagIDs
        self.isRecurring = isRecurring
        self.recurrenceIntervalDays = recurrenceIntervalDays
        self.recurrenceEndDate = recurrenceEndDate
        self.reminderEnabled = reminderEnabled
        self.reminderLeadMinutes = reminderLeadMinutes
    }

    static func newScheduled(
        date: Date,
        priority: Int = 3,
        startHour: Int = 9,
        endHour: Int? = nil,
        defaultLeadMinutes: Int = 5
    ) -> TaskDraft {
        let calendar = Calendar.planner
        let safeStart = min(max(startHour, 0), 23)
        let safeEnd = min(max(endHour ?? safeStart + 1, safeStart + 1), 24)
        return TaskDraft(
            kind: .scheduled,
            date: calendar.dayStart(for: date),
            startHour: safeStart,
            endHour: safeEnd,
            hasTime: true,
            priority: min(max(priority, 1), 5),
            isRecurring: false,
            recurrenceIntervalDays: 1,
            recurrenceEndDate: nil,
            reminderEnabled: true,
            reminderLeadMinutes: max(0, defaultLeadMinutes)
        )
    }

    static func newPermanent(priority: Int = 3, defaultLeadMinutes: Int = 5) -> TaskDraft {
        TaskDraft(
            kind: .permanent,
            date: Calendar.planner.dayStart(for: Date()),
            startHour: 9,
            endHour: 10,
            hasTime: false,
            priority: min(max(priority, 1), 5),
            isRecurring: false,
            recurrenceIntervalDays: 1,
            recurrenceEndDate: nil,
            reminderEnabled: false,
            reminderLeadMinutes: max(0, defaultLeadMinutes)
        )
    }

    var isValid: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var canRemind: Bool {
        kind == .scheduled || hasTime
    }

    /// Clamps every user/AI supplied value into the range supported by the hourly model.
    func normalized(calendar: Calendar = .planner) -> TaskDraft {
        var copy = self
        copy.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        copy.details = details.trimmingCharacters(in: .whitespacesAndNewlines)
        copy.date = calendar.dayStart(for: date)
        copy.priority = min(max(priority, 1), 5)
        copy.startHour = min(max(startHour, 0), 23)
        copy.endHour = min(max(endHour, copy.startHour + 1), 24)
        copy.reminderLeadMinutes = min(max(reminderLeadMinutes, 0), 10080)
        copy.tagIDs = uniqueTagIDs(tagIDs)
        copy.recurrenceIntervalDays = RecurrenceInterval.isValid(recurrenceIntervalDays) ? recurrenceIntervalDays : 1

        if copy.kind == .permanent {
            copy.hasTime = copy.hasTime
            copy.isRecurring = false
            copy.recurrenceEndDate = nil
            copy.reminderEnabled = copy.hasTime ? copy.reminderEnabled : false
        } else {
            copy.hasTime = true
            if copy.isRecurring {
                let fallbackEnd = calendar.day(after: copy.date, by: 30)
                let rawEnd = copy.recurrenceEndDate ?? fallbackEnd
                copy.recurrenceEndDate = max(calendar.dayStart(for: rawEnd), copy.date)
            } else {
                copy.recurrenceEndDate = nil
            }
        }
        return copy
    }

    private func uniqueTagIDs(_ ids: [UUID]) -> [UUID] {
        var seen = Set<UUID>()
        return ids.filter { seen.insert($0).inserted }
    }
}
