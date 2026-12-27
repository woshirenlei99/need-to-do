import Foundation
import Observation
import UserNotifications

struct ScheduledReminderSpec: Equatable, Sendable {
    let id: UUID
    let title: String
    let day: Date
    let startHour: Int
    let endHour: Int
    let priority: Int
    let isCompleted: Bool
    let reminderEnabled: Bool
    let leadMinutes: Int
}

struct PermanentReminderSpec: Equatable, Sendable {
    let id: UUID
    let title: String
    let priority: Int
    let startHour: Int?
    let endHour: Int?
    let reminderEnabled: Bool
    let leadMinutes: Int
    let lastCompletedDay: Date?
}

struct ReminderPlan: Equatable, Sendable {
    let identifier: String
    let title: String
    let body: String
    let triggerDate: Date
    let taskID: UUID
    let kind: String
}

enum ReminderPlanner {
    static func taskIdentifier(for id: UUID) -> String {
        "task-\(id.uuidString)"
    }

    static func isManagedIdentifier(_ identifier: String) -> Bool {
        identifier.hasPrefix("task-") || identifier.hasPrefix("permanent-")
    }

    static func startDate(
        day: Date,
        startHour: Int,
        calendar: Calendar = .planner
    ) -> Date? {
        guard (0...23).contains(startHour) else { return nil }
        let normalizedDay = calendar.dayStart(for: day)
        return calendar.date(bySettingHour: startHour, minute: 0, second: 0, of: normalizedDay)
            ?? calendar.hourDate(on: normalizedDay, hour: startHour)
    }

    static func triggerDate(
        day: Date,
        startHour: Int,
        leadMinutes: Int,
        calendar: Calendar = .planner
    ) -> Date? {
        guard let start = startDate(day: day, startHour: startHour, calendar: calendar) else {
            return nil
        }
        return start.addingTimeInterval(-Double(max(0, leadMinutes)) * 60)
    }

    static func permanentIdentifier(
        taskID: UUID,
        day: Date,
        startHour: Int,
        calendar: Calendar = .planner
    ) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: day)
        let datePart = String(
            format: "%04d%02d%02d",
            parts.year ?? 0,
            parts.month ?? 0,
            parts.day ?? 0
        )
        return "permanent-\(taskID.uuidString)-\(datePart)-\(String(format: "%02d", startHour))"
    }

    /// Pure planner: builds every local notification that should currently be
    /// pending. Completed tasks, disabled reminders and past trigger times are
    /// omitted. Timed permanent tasks get a rolling one-week batch of one-shot
    /// calendar triggers; the batch is rebuilt whenever the app becomes active.
    static func plan(
        scheduled: [ScheduledReminderSpec],
        permanent: [PermanentReminderSpec],
        now: Date = Date(),
        calendar: Calendar = .planner
    ) -> [ReminderPlan] {
        var plans: [ReminderPlan] = []

        for spec in scheduled {
            guard spec.reminderEnabled, !spec.isCompleted,
                  (0...23).contains(spec.startHour), spec.endHour > spec.startHour,
                  let trigger = triggerDate(
                    day: spec.day,
                    startHour: spec.startHour,
                    leadMinutes: spec.leadMinutes,
                    calendar: calendar
                  ),
                  trigger > now
            else { continue }

            let time = PlannerFormat.hourRange(spec.startHour, spec.endHour)
            plans.append(
                ReminderPlan(
                    identifier: taskIdentifier(for: spec.id),
                    title: spec.title,
                    body: "\(time) · 优先级 \(spec.priority)",
                    triggerDate: trigger,
                    taskID: spec.id,
                    kind: "scheduled"
                )
            )
        }

        let today = calendar.dayStart(for: now)
        for spec in permanent {
            guard spec.reminderEnabled,
                  let startHour = spec.startHour,
                  let endHour = spec.endHour,
                  (0...23).contains(startHour),
                  endHour > startHour
            else { continue }

            for offset in 0..<SettingsKeys.permanentReminderHorizonDays {
                guard let rawDay = calendar.date(byAdding: .day, value: offset, to: today) else { continue }
                let day = calendar.dayStart(for: rawDay)
                if let lastCompletedDay = spec.lastCompletedDay,
                   calendar.isDate(lastCompletedDay, inSameDayAs: day) {
                    continue
                }
                guard let trigger = triggerDate(
                    day: day,
                    startHour: startHour,
                    leadMinutes: spec.leadMinutes,
                    calendar: calendar
                ), trigger > now else { continue }
                let time = PlannerFormat.hourRange(startHour, endHour)
                plans.append(
                    ReminderPlan(
                        identifier: permanentIdentifier(
                            taskID: spec.id,
                            day: day,
                            startHour: startHour,
                            calendar: calendar
                        ),
                        title: spec.title,
                        body: "常驻 · \(time)",
                        triggerDate: trigger,
                        taskID: spec.id,
                        kind: "permanent"
                    )
                )
            }
        }

        return plans.sorted { lhs, rhs in
            if lhs.triggerDate != rhs.triggerDate { return lhs.triggerDate < rhs.triggerDate }
            return lhs.identifier < rhs.identifier
        }
    }
}

@MainActor
@Observable
final class NotificationCoordinator {
    private(set) var authorizationStatus: UNAuthorizationStatus = .notDetermined
    private(set) var lastScheduleError: String?

    private let center: UNUserNotificationCenter
    @ObservationIgnored private var isReconciling = false
    @ObservationIgnored private var queuedRequest: ReconcileRequest?

    private struct ReconcileRequest {
        let scheduled: [ScheduledReminderSpec]
        let permanent: [PermanentReminderSpec]
        let requestAuthorizationIfNeeded: Bool
        let now: Date
        let calendar: Calendar
    }

    init(center: UNUserNotificationCenter = .current()) {
        self.center = center
    }

    var isAuthorized: Bool {
        switch authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            return true
        case .denied, .notDetermined:
            return false
        @unknown default:
            return false
        }
    }

    var statusDescription: String {
        switch authorizationStatus {
        case .authorized: return "通知已开启"
        case .provisional: return "通知已临时开启"
        case .ephemeral: return "通知已开启"
        case .denied: return "通知已被系统关闭"
        case .notDetermined: return "尚未请求通知权限"
        @unknown default: return "未知通知状态"
        }
    }

    func refreshAuthorizationStatus() async {
        let settings = await center.notificationSettings()
        authorizationStatus = settings.authorizationStatus
    }

    @discardableResult
    func requestAuthorizationIfNeeded() async -> Bool {
        await refreshAuthorizationStatus()
        if authorizationStatus == .notDetermined {
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
            await refreshAuthorizationStatus()
        }
        return isAuthorized
    }

    /// Rebuilds every local reminder managed by this app. Reconciliations are
    /// serialized: if a save happens while a slow rebuild is awaiting the
    /// notification center, only the latest request is queued and runs next.
    func reconcile(
        scheduled: [ScheduledReminderSpec],
        permanent: [PermanentReminderSpec],
        requestAuthorizationIfNeeded: Bool = true,
        now: Date = Date(),
        calendar: Calendar = .planner
    ) async {
        let request = ReconcileRequest(
            scheduled: scheduled,
            permanent: permanent,
            requestAuthorizationIfNeeded: requestAuthorizationIfNeeded,
            now: now,
            calendar: calendar
        )
        if isReconciling {
            queuedRequest = request
            return
        }
        isReconciling = true
        var nextRequest: ReconcileRequest? = request
        while let current = nextRequest {
            queuedRequest = nil
            await performReconcile(current)
            nextRequest = queuedRequest
        }
        isReconciling = false
    }

    private func performReconcile(_ request: ReconcileRequest) async {
        lastScheduleError = nil

        await refreshAuthorizationStatus()
        let hasReminderCandidates = request.scheduled.contains { spec in
            spec.reminderEnabled && !spec.isCompleted
                && (0...23).contains(spec.startHour) && spec.endHour > spec.startHour
        } || request.permanent.contains { spec in
            guard spec.reminderEnabled, let start = spec.startHour, let end = spec.endHour else {
                return false
            }
            return (0...23).contains(start) && end > start
        }
        if request.requestAuthorizationIfNeeded, authorizationStatus == .notDetermined, hasReminderCandidates {
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
            await refreshAuthorizationStatus()
        }

        let pending = await center.pendingNotificationRequests()
        let managedIdentifiers = pending
            .map(\.identifier)
            .filter(ReminderPlanner.isManagedIdentifier)
        if !managedIdentifiers.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: managedIdentifiers)
        }

        if !isAuthorized {
            authorizationStatus = await center.notificationSettings().authorizationStatus
            return
        }

        let plans = ReminderPlanner.plan(
            scheduled: request.scheduled,
            permanent: request.permanent,
            now: request.now,
            calendar: request.calendar
        )
        for plan in plans {
            guard !Task.isCancelled else { return }
            let content = UNMutableNotificationContent()
            content.title = plan.title
            content.body = plan.body
            content.sound = .default
            content.userInfo = [
                "taskID": plan.taskID.uuidString,
                "title": plan.title,
                "kind": plan.kind
            ]
            let components = request.calendar.dateComponents(
                [.year, .month, .day, .hour, .minute, .second],
                from: plan.triggerDate
            )
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            let request = UNNotificationRequest(
                identifier: plan.identifier,
                content: content,
                trigger: trigger
            )
            do {
                try await center.add(request)
            } catch {
                lastScheduleError = error.localizedDescription
            }
        }
    }

    func clearManagedNotifications() async {
        let pending = await center.pendingNotificationRequests()
        let managedIdentifiers = pending
            .map(\.identifier)
            .filter(ReminderPlanner.isManagedIdentifier)
        center.removePendingNotificationRequests(withIdentifiers: managedIdentifiers)
    }
}
