import Foundation

/// A value snapshot used by all pure schedule builders.
struct ScheduleEntry: Identifiable, Equatable, Sendable {
    let id: UUID
    let title: String
    let date: Date
    let startHour: Int
    let endHour: Int
    let priority: Int
    let sortOrder: Double
    let createdAt: Date
    let isCompleted: Bool
    let isPermanent: Bool

    var durationHours: Int { max(0, endHour - startHour) }
    var isTimed: Bool { startHour >= 0 && endHour <= 24 && endHour > startHour }
}

extension ScheduleEntry {
    init(task: PlannerTask) {
        self.init(
            id: task.id,
            title: task.title,
            date: task.date,
            startHour: task.startHour,
            endHour: task.endHour,
            priority: task.priority,
            sortOrder: task.sortOrder,
            createdAt: task.createdAt,
            isCompleted: task.isCompleted,
            isPermanent: false
        )
    }

    init(permanent: PermanentTask, on day: Date, calendar: Calendar = .planner) {
        self.init(
            id: permanent.id,
            title: permanent.title,
            date: calendar.dayStart(for: day),
            startHour: permanent.startHour ?? 0,
            endHour: permanent.endHour ?? 0,
            priority: permanent.priority,
            sortOrder: permanent.sortOrder,
            createdAt: permanent.createdAt,
            isCompleted: permanent.isCompleted(on: day, calendar: calendar),
            isPermanent: true
        )
    }
}

enum ScheduleOrdering {
    /// Priority 5 → 1, then the manual order from the priority section, then
    /// scheduled tasks before permanent tasks for deterministic ties.
    static func comesBefore(_ lhs: ScheduleEntry, _ rhs: ScheduleEntry) -> Bool {
        if lhs.priority != rhs.priority { return lhs.priority > rhs.priority }
        if lhs.sortOrder != rhs.sortOrder { return lhs.sortOrder < rhs.sortOrder }
        if lhs.isPermanent != rhs.isPermanent { return !lhs.isPermanent && rhs.isPermanent }
        if lhs.createdAt != rhs.createdAt { return lhs.createdAt < rhs.createdAt }
        return lhs.id.uuidString < rhs.id.uuidString
    }

    static func displaySorted(_ entries: [ScheduleEntry]) -> [ScheduleEntry] {
        entries.sorted(by: comesBefore)
    }
}

struct TimelineBlock: Identifiable, Equatable, Sendable {
    let id: String
    let priority: Int
    let startHour: Int
    let endHour: Int
    let entries: [ScheduleEntry]

    var titles: [String] { entries.map(\.title) }
}

enum TimelineBuilder {
    /// Groups overlapping tasks independently inside each priority column.
    /// Touching intervals (09–10 and 10–11) stay separate; a chain of overlaps
    /// becomes one union block. Entries inside a block follow the first
    /// section's priority/manual ordering.
    static func blocks(from entries: [ScheduleEntry]) -> [TimelineBlock] {
        let timed = entries.filter {
            !$0.isCompleted && $0.isTimed && (1...5).contains($0.priority)
        }
        var result: [TimelineBlock] = []

        for priority in Array(1...5).reversed() {
            let group = timed.filter { $0.priority == priority }
            guard !group.isEmpty else { continue }

            let sorted = group.sorted { lhs, rhs in
                if lhs.startHour != rhs.startHour { return lhs.startHour < rhs.startHour }
                if lhs.endHour != rhs.endHour { return lhs.endHour < rhs.endHour }
                return ScheduleOrdering.comesBefore(lhs, rhs)
            }

            var cluster: [ScheduleEntry] = []
            var clusterEnd = 0

            func flushCluster() {
                guard let first = cluster.first else { return }
                let ordered = ScheduleOrdering.displaySorted(cluster)
                let start = cluster.map(\.startHour).min() ?? first.startHour
                let end = cluster.map(\.endHour).max() ?? first.endHour
                result.append(
                    TimelineBlock(
                        id: "\(priority)-\(first.id.uuidString)",
                        priority: priority,
                        startHour: start,
                        endHour: end,
                        entries: ordered
                    )
                )
                cluster = []
                clusterEnd = 0
            }

            for entry in sorted {
                if cluster.isEmpty {
                    cluster = [entry]
                    clusterEnd = entry.endHour
                } else if entry.startHour < clusterEnd {
                    cluster.append(entry)
                    clusterEnd = max(clusterEnd, entry.endHour)
                } else {
                    flushCluster()
                    cluster = [entry]
                    clusterEnd = entry.endHour
                }
            }
            flushCluster()
        }

        return result.sorted { lhs, rhs in
            if lhs.priority != rhs.priority { return lhs.priority > rhs.priority }
            if lhs.startHour != rhs.startHour { return lhs.startHour < rhs.startHour }
            return lhs.endHour < rhs.endHour
        }
    }
}

struct WeekBlock: Identifiable, Equatable, Sendable {
    let id: String
    let entryID: UUID
    let dayIndex: Int
    let laneIndex: Int
    let laneCount: Int
    let startHour: Int
    let endHour: Int
    let priority: Int
    let title: String
}

enum WeekBuilder {
    static func weekDates(containing date: Date, calendar: Calendar = .planner) -> [Date] {
        let start = calendar.weekStart(for: date)
        return (0..<7).map { calendar.day(after: start, by: $0) }
    }

    /// Packs overlapping tasks side-by-side inside each day column. There are
    /// no morning/noon/evening buckets: blocks stay aligned to the hourly grid.
    static func blocks(
        forWeekStarting weekStart: Date,
        entries: [ScheduleEntry],
        calendar: Calendar = .planner
    ) -> [WeekBlock] {
        let start = calendar.weekStart(for: weekStart)
        let timed = entries.filter { $0.isTimed && !$0.isCompleted }
        var result: [WeekBlock] = []

        for dayIndex in 0..<7 {
            let day = calendar.day(after: start, by: dayIndex)
            let dayEntries = timed.filter { calendar.isDate($0.date, inSameDayAs: day) }
            result.append(contentsOf: packDay(dayEntries, dayIndex: dayIndex))
        }
        return result
    }

    private static func packDay(_ entries: [ScheduleEntry], dayIndex: Int) -> [WeekBlock] {
        guard !entries.isEmpty else { return [] }
        let sorted = entries.sorted { lhs, rhs in
            if lhs.startHour != rhs.startHour { return lhs.startHour < rhs.startHour }
            if lhs.endHour != rhs.endHour { return lhs.endHour < rhs.endHour }
            return ScheduleOrdering.comesBefore(lhs, rhs)
        }

        var result: [WeekBlock] = []
        var cluster: [ScheduleEntry] = []
        var clusterEnd = 0

        for entry in sorted {
            if cluster.isEmpty {
                cluster = [entry]
                clusterEnd = entry.endHour
            } else if entry.startHour < clusterEnd {
                cluster.append(entry)
                clusterEnd = max(clusterEnd, entry.endHour)
            } else {
                result.append(contentsOf: packCluster(cluster, dayIndex: dayIndex))
                cluster = [entry]
                clusterEnd = entry.endHour
            }
        }
        if !cluster.isEmpty {
            result.append(contentsOf: packCluster(cluster, dayIndex: dayIndex))
        }
        return result
    }

    private static func packCluster(_ cluster: [ScheduleEntry], dayIndex: Int) -> [WeekBlock] {
        var laneEnds: [Int] = []
        var placed: [(entry: ScheduleEntry, lane: Int)] = []

        for entry in cluster {
            if let lane = laneEnds.firstIndex(where: { $0 <= entry.startHour }) {
                laneEnds[lane] = entry.endHour
                placed.append((entry, lane))
            } else {
                laneEnds.append(entry.endHour)
                placed.append((entry, laneEnds.count - 1))
            }
        }

        let laneCount = max(1, laneEnds.count)
        return placed.map { item in
            WeekBlock(
                id: "\(dayIndex)-\(item.entry.id.uuidString)",
                entryID: item.entry.id,
                dayIndex: dayIndex,
                laneIndex: item.lane,
                laneCount: laneCount,
                startHour: item.entry.startHour,
                endHour: item.entry.endHour,
                priority: item.entry.priority,
                title: item.entry.title
            )
        }
    }
}

enum MonthCounts {
    /// The month overview shows only a total per day. Totals include every
    /// dated task assigned to the day (completed or not) plus permanent tasks.
    static func counts(
        forMonthContaining date: Date,
        scheduledEntries: [ScheduleEntry],
        permanentCount: Int,
        calendar: Calendar = .planner
    ) -> [Date: Int] {
        let monthStart = calendar.monthStart(for: date)
        let month = calendar.component(.month, from: monthStart)
        let year = calendar.component(.year, from: monthStart)
        guard let dayRange = calendar.range(of: .day, in: .month, for: monthStart) else { return [:] }

        var result: [Date: Int] = [:]
        for offset in 0..<dayRange.count {
            if let day = calendar.date(byAdding: .day, value: offset, to: monthStart) {
                result[calendar.dayStart(for: day)] = max(0, permanentCount)
            }
        }

        for entry in scheduledEntries {
            let day = calendar.dayStart(for: entry.date)
            guard calendar.component(.year, from: day) == year,
                  calendar.component(.month, from: day) == month,
                  result[day] != nil else { continue }
            result[day, default: 0] += 1
        }
        return result
    }
}

enum RecurrenceEngine {
    /// Returns the first cadence date strictly after both the occurrence's own
    /// date and `today`, capped by the inclusive end date.
    static func nextOccurrenceDate(
        after date: Date,
        everyDays intervalDays: Int,
        notBeforeOrOn floorDate: Date,
        endDate: Date?,
        calendar: Calendar = .planner
    ) -> Date? {
        guard RecurrenceInterval.isValid(intervalDays) else { return nil }
        let anchor = calendar.dayStart(for: date)
        let floor = max(anchor, calendar.dayStart(for: floorDate))
        guard var candidate = calendar.date(byAdding: .day, value: intervalDays, to: anchor) else {
            return nil
        }
        candidate = calendar.dayStart(for: candidate)

        var safety = 0
        while candidate <= floor && safety < 10000 {
            guard let next = calendar.date(byAdding: .day, value: intervalDays, to: candidate) else {
                return nil
            }
            candidate = calendar.dayStart(for: next)
            safety += 1
        }
        guard candidate > floor else { return nil }

        if let endDate, candidate > calendar.dayStart(for: endDate) {
            return nil
        }
        return candidate
    }

    static func nextOccurrenceDate(
        for task: PlannerTask,
        today: Date = Date(),
        calendar: Calendar = .planner
    ) -> Date? {
        guard task.recurrenceIntervalDays > 0 else { return nil }
        return nextOccurrenceDate(
            after: task.date,
            everyDays: task.recurrenceIntervalDays,
            notBeforeOrOn: today,
            endDate: task.recurrenceEndDate,
            calendar: calendar
        )
    }
}

enum ScheduleAssembler {
    /// Everything that should be drawn in the day timeline: pending dated
    /// tasks for the day plus timed permanent tasks that are not completed on
    /// that day.
    static func dayEntries(
        date: Date,
        tasks: [PlannerTask],
        permanents: [PermanentTask],
        calendar: Calendar = .planner
    ) -> [ScheduleEntry] {
        let day = calendar.dayStart(for: date)
        var entries = tasks
            .filter { !$0.isCompleted && calendar.isDate($0.date, inSameDayAs: day) }
            .map(ScheduleEntry.init(task:))
        entries.append(contentsOf: permanents.compactMap { permanent in
            guard permanent.hasTime, !permanent.isCompleted(on: day, calendar: calendar) else { return nil }
            return ScheduleEntry(permanent: permanent, on: day, calendar: calendar)
        })
        return entries
    }

    static func weekEntries(
        weekStart: Date,
        tasks: [PlannerTask],
        permanents: [PermanentTask],
        calendar: Calendar = .planner
    ) -> [ScheduleEntry] {
        let start = calendar.weekStart(for: weekStart)
        var entries: [ScheduleEntry] = []
        for offset in 0..<7 {
            let day = calendar.day(after: start, by: offset)
            entries.append(contentsOf: dayEntries(date: day, tasks: tasks, permanents: permanents, calendar: calendar))
        }
        return entries
    }
}
