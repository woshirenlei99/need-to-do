import Foundation

enum SettingsKeys {
    static let defaultReminderMinutes = "defaultReminderMinutes"
    static let speechRemindersEnabled = "speechRemindersEnabled"

    static let groqEndpoint = "https://api.groq.com/openai/v1/audio/transcriptions"
    static let deepSeekEndpoint = "https://api.deepseek.com/chat/completions"
    static let groqModel = "whisper-large-v3"
    static let deepSeekModel = "deepseek-chat"
    static let groqKeychainAccount = "groq_api_key"
    static let deepSeekKeychainAccount = "deepseek_api_key"
    static let keychainService = "com.personal.dayflow.api-keys"

    /// iOS keeps at most 64 pending local notifications. Seven days per timed
    /// permanent task leaves room for regular reminders while still recovering
    /// automatically whenever the app is opened.
    static let permanentReminderHorizonDays = 7

    static func registerDefaults(using defaults: UserDefaults = .standard) {
        defaults.register(defaults: [
            defaultReminderMinutes: 5,
            speechRemindersEnabled: false
        ])
    }

    static func defaultReminderValue(using defaults: UserDefaults = .standard) -> Int {
        let stored = (defaults.object(forKey: defaultReminderMinutes) as? Int) ?? 5
        return min(max(stored, 0), 10080)
    }
}
