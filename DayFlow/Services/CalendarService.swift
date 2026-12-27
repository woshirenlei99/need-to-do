import EventKit
import Foundation

/// The subset of EventKit authorization that matters for reading calendar
/// events. Keeping it separate from `EKAuthorizationStatus` lets SwiftUI views
/// switch over a small, `Equatable` value without importing EventKit.
enum CalendarAccessState: Equatable, Sendable {
    case notDetermined
    case fullAccess
    case writeOnly
    case denied
    case restricted
    case unknown

    init(status: EKAuthorizationStatus) {
        switch status {
        case .notDetermined:
            self = .notDetermined
        case .fullAccess:
            self = .fullAccess
        case .writeOnly:
            self = .writeOnly
        case .denied:
            self = .denied
        case .restricted:
            self = .restricted
        case .authorized:
            // Legacy value returned by older systems; it meant full event access.
            self = .fullAccess
        @unknown default:
            self = .unknown
        }
    }

    /// Only complete ("full") event access is enough to read the user's events.
    var isFullAccess: Bool { self == .fullAccess }

    var title: String {
        switch self {
        case .notDetermined: return "尚未授权日历访问"
        case .fullAccess: return "已获得完整日历访问权限"
        case .writeOnly: return "仅有日历写入权限"
        case .denied: return "日历访问已被拒绝"
        case .restricted: return "日历访问受限"
        case .unknown: return "日历授权状态未知"
        }
    }
}

/// Lightweight, UI-facing snapshot of one system calendar event. `startHour`
/// and `endHour` are hour slots relative to the selected day: the start is the
/// hour containing the event's start, and the end is rounded up to the next
/// whole hour. All-day events never carry usable slots.
struct DayCalendarEvent: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let start: Date
    let end: Date
    let isAllDay: Bool
    let startHour: Int?
    let endHour: Int?
    let calendarName: String

    init(
        id: String,
        title: String,
        start: Date,
        end: Date,
        isAllDay: Bool,
        startHour: Int?,
        endHour: Int?,
        calendarName: String
    ) {
        self.id = id
        self.title = title
        self.start = start
        self.end = end
        self.isAllDay = isAllDay
        self.startHour = startHour
        self.endHour = endHour
        self.calendarName = calendarName
    }

    /// A timed event whose rounded hour range can be copied into the editor.
    /// All-day events (and anything without a usable hour range) are not
    /// applicable as a time slot.
    var isSlotApplicable: Bool {
        guard !isAllDay, let startHour = startHour, let endHour = endHour else { return false }
        return (0...23).contains(startHour)
            && (1...24).contains(endHour)
            && endHour > startHour
    }

    /// Real clock time for display, e.g. "09:30–10:45". All-day events show "全天".
    var timeText: String {
        guard !isAllDay else { return "全天" }
        return "\(PlannerFormat.timeLabel(start))–\(PlannerFormat.timeLabel(end))"
    }

    /// Rounded hourly range that would be written into the task draft.
    var slotText: String {
        guard let startHour = startHour, let endHour = endHour, endHour > startHour else { return "" }
        return PlannerFormat.hourRange(startHour, endHour)
    }
}

extension DayCalendarEvent {
    /// Maps an `EKEvent` into the app's hourly model. All-day events are kept
    /// (flagged, with no hour slots) so the picker can list them separately and
    /// mark them as not applicable. The identifier includes the occurrence's
    /// start timestamp so recurring events never collide in a `ForEach`.
    init(event: EKEvent, dayStart: Date, calendar: Calendar = .planner) {
        let startDate = event.startDate ?? dayStart
        let endDate = event.endDate ?? startDate
        let allDay = event.isAllDay
        let range: (startHour: Int, endHour: Int)? = allDay
            ? nil
            : CalendarService.hourRange(forStart: startDate, end: endDate, on: dayStart, calendar: calendar)

        let rawTitle = (event.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let baseID: String
        if let identifier = event.eventIdentifier, !identifier.isEmpty {
            baseID = identifier
        } else {
            baseID = event.calendarItemIdentifier
        }

        self.init(
            id: "\(baseID)-\(Int(startDate.timeIntervalSince1970))",
            title: rawTitle.isEmpty ? "未命名日程" : rawTitle,
            start: startDate,
            end: endDate,
            isAllDay: allDay,
            startHour: range?.startHour,
            endHour: range?.endHour,
            calendarName: event.calendar?.title ?? "系统日历"
        )
    }
}

/// Read-only EventKit helper. It requests full event access, reads events for a
/// single day and maps them to hour slots. It never writes to the system
/// calendar and never persists event data; callers keep the returned value only
/// in memory for the lifetime of the picker sheet.
final class CalendarService {
    private let store: EKEventStore

    /// Human-readable description of the most recent failed authorization
    /// request, if any. Reset at the start of every `requestFullAccess()` call.
    private(set) var lastErrorMessage: String?

    init(store: EKEventStore = EKEventStore()) {
        self.store = store
    }

    var authorizationState: CalendarAccessState {
        CalendarAccessState(status: EKEventStore.authorizationStatus(for: .event))
    }

    /// Refreshes the authorization status and, when necessary, asks for full
    /// calendar access through the iOS 17 `requestFullAccessToEvents` API.
    /// Already-denied or restricted access is returned without prompting again;
    /// `.writeOnly` and `.notDetermined` are eligible for the full-access prompt.
    @discardableResult
    func requestFullAccess() async -> CalendarAccessState {
        lastErrorMessage = nil
        let current = authorizationState
        switch current {
        case .fullAccess, .denied, .restricted:
            return current
        case .notDetermined, .writeOnly, .unknown:
            break
        }

        do {
            _ = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Bool, Error>) in
                store.requestFullAccessToEvents { granted, error in
                    if let error {
                        continuation.resume(throwing: error)
                    } else {
                        continuation.resume(returning: granted)
                    }
                }
            }
        } catch {
            lastErrorMessage = "请求日历访问失败：\(error.localizedDescription)"
            return authorizationState
        }
        // The authorization status is the source of truth, not the boolean.
        return authorizationState
    }

    /// Reads only the events that overlap the selected day. The result is sorted
    /// by start time (then end time and id) and is never cached on disk.
    func events(on date: Date, calendar: Calendar = .planner) -> [DayCalendarEvent] {
        guard authorizationState == .fullAccess else { return [] }
        let dayStart = calendar.dayStart(for: date)
        let nextDayStart = calendar.day(after: dayStart, by: 1)
        let predicate = store.predicateForEvents(withStart: dayStart, end: nextDayStart, calendars: nil)
        let matches = store.events(matching: predicate)
        let mapped = matches.map { DayCalendarEvent(event: $0, dayStart: dayStart, calendar: calendar) }
        return mapped.sorted { lhs, rhs in
            if lhs.start != rhs.start { return lhs.start < rhs.start }
            if lhs.end != rhs.end { return lhs.end < rhs.end }
            return lhs.id < rhs.id
        }
    }

    /// Converts an event's real start/end into the editor's whole-hour model.
    ///
    /// - The start hour is the hour containing the event's start (0…23). Events
    ///   that began before the selected day start at hour 0.
    /// - The end hour is the end rounded **up** to a whole hour, always at least
    ///   `startHour + 1`, and at most 24 (midnight at the end of the day).
    static func hourRange(
        forStart start: Date,
        end: Date,
        on day: Date,
        calendar: Calendar = .planner
    ) -> (startHour: Int, endHour: Int) {
        let dayStart = calendar.dayStart(for: day)
        let nextDayStart = calendar.day(after: dayStart, by: 1)

        let startHour: Int
        if start <= dayStart {
            startHour = 0
        } else if start >= nextDayStart {
            startHour = 23
        } else {
            startHour = min(max(calendar.component(.hour, from: start), 0), 23)
        }

        let endHour: Int
        if end >= nextDayStart {
            endHour = 24
        } else if end <= dayStart {
            endHour = startHour + 1
        } else {
            let parts = calendar.dateComponents([.hour, .minute, .second, .nanosecond], from: end)
            let wallHour = parts.hour ?? 0
            let hasRemainder = (parts.minute ?? 0) > 0
                || (parts.second ?? 0) > 0
                || (parts.nanosecond ?? 0) > 0
            let roundedUp = wallHour + (hasRemainder ? 1 : 0)
            endHour = max(startHour + 1, roundedUp)
        }

        return (startHour, min(max(endHour, startHour + 1), 24))
    }
}
