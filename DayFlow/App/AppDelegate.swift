import UIKit
import UserNotifications

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    /// Foreground reminders must still show a banner and play the notification
    /// sound. When voice mode is enabled, the task title alone is also spoken.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        let rawTitle = notification.request.content.userInfo["title"] as? String
        let title = rawTitle ?? notification.request.content.title
        if UserDefaults.standard.bool(forKey: SettingsKeys.speechRemindersEnabled), !title.isEmpty {
            Task { @MainActor in
                SpeechAnnouncer.shared.announce(title: title)
            }
        }
        completionHandler([.banner, .sound, .list])
    }
}
