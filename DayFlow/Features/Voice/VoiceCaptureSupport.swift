import Foundation

/// The distinct failure modes the voice capture flow can surface. Each stage
/// gets its own retry label so "重试转写" and "重试解析" never do the wrong thing.
struct VoiceCaptureFailure: Equatable, Sendable {
    enum Stage: Equatable, Sendable {
        case permission
        case recording
        case transcription
        case parsing
    }

    let stage: Stage
    let title: String
    let message: String

    var symbolName: String {
        switch stage {
        case .permission:
            return "mic.slash.fill"
        case .recording:
            return "exclamationmark.triangle.fill"
        case .transcription:
            return "waveform"
        case .parsing:
            return "sparkles"
        }
    }
}

/// The explicit state machine for `VoiceCaptureView`:
/// preparing -> missingKeys / idle -> requestingPermission -> recording ->
/// transcribing -> parsing -> reviewing -> saving -> saved, with `failed`
/// side-states that know how to retry.
enum VoiceCapturePhase: Equatable, Sendable {
    case preparing
    case missingKeys
    case idle
    case requestingPermission
    case recording
    case transcribing
    case parsing
    case reviewing
    case saving
    case saved
    case failed(VoiceCaptureFailure)

    /// While busy or reviewing drafts, a swipe-down dismissal is blocked so a
    /// stray gesture cannot throw away an in-flight recording or a reviewed
    /// draft list. The explicit close button remains available and cancels
    /// tasks / deletes the audio temp file.
    var blocksInteractiveDismiss: Bool {
        switch self {
        case .requestingPermission, .recording, .transcribing, .parsing, .reviewing, .saving:
            return true
        default:
            return false
        }
    }
}

/// Small pure formatting helpers shared by the review cards. All text is
/// localized Chinese and uses the same hour/date vocabulary as the rest of the app.
enum VoiceCaptureFormatting {
    /// `mm:ss` for the recording timer.
    static func durationText(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        return String(format: "%02d:%02d", total / 60, total % 60)
    }

    /// Date + time range for a scheduled task, or the "常驻" description for a
    /// permanent task (timed or timeless).
    static func scheduleText(for draft: TaskDraft, calendar: Calendar = .planner) -> String {
        let normalized = draft.normalized(calendar: calendar)
        switch normalized.kind {
        case .scheduled:
            let day = "\(PlannerFormat.monthDay(normalized.date, calendar: calendar)) \(PlannerFormat.weekdayShort(normalized.date, calendar: calendar))"
            return "\(day) · \(PlannerFormat.hourRange(normalized.startHour, normalized.endHour))"
        case .permanent:
            if normalized.hasTime {
                return "常驻 · 每天 \(PlannerFormat.hourRange(normalized.startHour, normalized.endHour))"
            }
            return "常驻 · 每天出现，不限时段"
        }
    }

    /// Recurrence summary, or `nil` when the draft does not repeat.
    static func recurrenceText(for draft: TaskDraft, calendar: Calendar = .planner) -> String? {
        guard draft.kind == .scheduled, draft.isRecurring else { return nil }
        let cadence = RecurrenceInterval(rawValue: draft.recurrenceIntervalDays)?.detail
            ?? "每 \(draft.recurrenceIntervalDays) 天"
        if let end = draft.recurrenceEndDate {
            return "\(cadence)，至 \(PlannerFormat.monthDay(end, calendar: calendar))"
        }
        return cadence
    }

    /// Reminder summary (lead minutes, "准点", or "不提醒").
    static func reminderText(for draft: TaskDraft) -> String {
        guard draft.canRemind, draft.reminderEnabled else { return "不提醒" }
        if draft.reminderLeadMinutes <= 0 { return "准点提醒" }
        return "提前 \(draft.reminderLeadMinutes) 分钟提醒"
    }
}
