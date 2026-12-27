import SwiftData
import SwiftUI

@main
@MainActor
struct DayFlowApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    @State private var appState: AppState
    @State private var repository: TaskRepository
    @State private var notifications: NotificationCoordinator
    @State private var syncMonitor: SyncMonitor

    private let container: ModelContainer

    init() {
        SettingsKeys.registerDefaults()
        let persistence = PersistenceController.make()
        let notificationCoordinator = NotificationCoordinator()
        let taskRepository = TaskRepository(
            context: persistence.container.mainContext,
            notifications: notificationCoordinator
        )

        self.container = persistence.container
        _appState = State(initialValue: AppState())
        _repository = State(initialValue: taskRepository)
        _notifications = State(initialValue: notificationCoordinator)
        _syncMonitor = State(initialValue: SyncMonitor(mode: persistence.mode))
    }

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environment(appState)
                .environment(repository)
                .environment(notifications)
                .environment(syncMonitor)
                .environment(\.locale, Locale(identifier: "zh_CN"))
                .tint(Color.brand)
                .task {
                    syncMonitor.start()
                    await notifications.refreshAuthorizationStatus()
                    repository.refreshReminders(requestPermission: false)
                }
        }
        .modelContainer(container)
    }
}
