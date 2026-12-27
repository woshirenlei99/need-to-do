import Foundation
import Observation
import SwiftUI

enum AppTab: Hashable {
    case day
    case week
    case month
    case settings
}

struct ToastMessage: Identifiable {
    let id = UUID()
    let text: String
    let actionTitle: String?
    let action: (() -> Void)?
}

@MainActor
@Observable
final class AppState {
    var selectedDate: Date
    var selectedTab: AppTab = .day
    var toast: ToastMessage?

    @ObservationIgnored private var toastDismissTask: Task<Void, Never>?
    @ObservationIgnored private var lastKnownToday: Date

    init(selectedDate: Date = Calendar.planner.dayStart(for: Date())) {
        self.selectedDate = selectedDate
        self.lastKnownToday = Calendar.planner.dayStart(for: Date())
    }

    func selectDay(_ date: Date) {
        selectedDate = Calendar.planner.dayStart(for: date)
        withAnimation(.snappy(duration: 0.25)) {
            selectedTab = .day
        }
    }

    func goToToday() {
        selectedDate = Calendar.planner.dayStart(for: Date())
    }

    /// Called when the app becomes active. If the calendar day changed while
    /// the app was in the background and the user was following "today", move
    /// the shared date forward so daily tasks and the timeline show the new day.
    func handleAppBecameActive() {
        let calendar = Calendar.planner
        let today = calendar.dayStart(for: Date())
        guard !calendar.isDate(today, inSameDayAs: lastKnownToday) else { return }
        if calendar.isDate(selectedDate, inSameDayAs: lastKnownToday) {
            selectedDate = today
        }
        lastKnownToday = today
    }

    func showToast(
        _ text: String,
        actionTitle: String? = nil,
        action: (() -> Void)? = nil
    ) {
        let message = ToastMessage(text: text, actionTitle: actionTitle, action: action)
        toastDismissTask?.cancel()
        withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
            toast = message
        }
        toastDismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 5_200_000_000)
            guard !Task.isCancelled, self?.toast?.id == message.id else { return }
            withAnimation(.easeInOut(duration: 0.2)) {
                self?.toast = nil
            }
        }
    }

    func dismissToast() {
        toastDismissTask?.cancel()
        toastDismissTask = nil
        withAnimation(.easeInOut(duration: 0.2)) {
            toast = nil
        }
    }

    func performToastAction() {
        guard let message = toast else { return }
        let action = message.action
        dismissToast()
        action?()
    }
}
