import SwiftUI

@MainActor
struct RootTabView: View {
    @Environment(AppState.self) private var appState
    @Environment(TaskRepository.self) private var repository
    @Environment(NotificationCoordinator.self) private var notifications
    @Environment(SyncMonitor.self) private var syncMonitor
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        @Bindable var appState = appState

        ZStack(alignment: .bottom) {
            TabView(selection: $appState.selectedTab) {
                DayView()
                    .tag(AppTab.day)
                    .tabItem {
                        Label("日程", systemImage: "sun.max.fill")
                    }

                WeekView()
                    .tag(AppTab.week)
                    .tabItem {
                        Label("周总览", systemImage: "calendar")
                    }

                MonthView()
                    .tag(AppTab.month)
                    .tabItem {
                        Label("月总览", systemImage: "square.grid.2x2")
                    }

                SettingsView()
                    .tag(AppTab.settings)
                    .tabItem {
                        Label("设置", systemImage: "slider.horizontal.3")
                    }
            }

            if let toast = appState.toast {
                ToastBanner(
                    toast: toast,
                    onAction: { appState.performToastAction() },
                    onDismiss: { appState.dismissToast() }
                )
                .padding(.bottom, 68)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .zIndex(10)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            appState.handleAppBecameActive()
            repository.handleAppBecameActive()
            Task { await notifications.refreshAuthorizationStatus() }
        }
        .onChange(of: syncMonitor.phase) { _, phase in
            // A CloudKit import can add, edit or delete tasks while the app is
            // already open. Rebuild local reminders after each completed sync
            // so pending notifications follow the newly imported data.
            if case .synced = phase {
                repository.handleAppBecameActive()
            }
        }
    }
}
