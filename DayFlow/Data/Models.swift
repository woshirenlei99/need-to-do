import Foundation
import SwiftData

@Model
final class PlannerTask {
    var id: UUID = UUID()
    var title: String = ""
    var details: String = ""
    var date: Date = Date()
    var startHour: Int = 9
    var endHour: Int = 10
    var priority: Int = 3
    var sortOrder: Double = 0
    var tagIDs: String = ""
    var isCompleted: Bool = false
    var completedAt: Date?
    var recurrenceIntervalDays: Int = 0
    var recurrenceEndDate: Date?
    var seriesID: UUID?
    var generatedFromTaskID: UUID?
    var reminderEnabled: Bool = true
    var reminderLeadMinutes: Int = 5
    var createdAt: Date = Date()
    var updatedAt: Date = Date()

    init() {}
}

@Model
final class PermanentTask {
    var id: UUID = UUID()
    var title: String = ""
    var details: String = ""
    var priority: Int = 3
    var sortOrder: Double = 0
    var tagIDs: String = ""
    var startHour: Int?
    var endHour: Int?
    var lastCompletedDay: Date?
    var reminderEnabled: Bool = true
    var reminderLeadMinutes: Int = 5
    var createdAt: Date = Date()
    var updatedAt: Date = Date()

    init() {}

    var hasTime: Bool {
        startHour != nil && endHour != nil
    }

    func isCompleted(on date: Date, calendar: Calendar = .planner) -> Bool {
        guard let lastCompletedDay else { return false }
        return calendar.isDate(lastCompletedDay, inSameDayAs: date)
    }
}

@Model
final class PlannerTag {
    var id: UUID = UUID()
    var name: String = ""
    var colorHex: String = "3B82F6"
    var createdAt: Date = Date()

    init() {}
}

extension PlannerTask {
    var isRecurring: Bool {
        recurrenceIntervalDays > 0
    }

    var tagIDSet: Set<UUID> {
        TagCodec.decode(tagIDs)
    }
}

extension PermanentTask {
    var tagIDSet: Set<UUID> {
        TagCodec.decode(tagIDs)
    }
}
