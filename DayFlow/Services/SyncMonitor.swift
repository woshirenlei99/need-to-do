import CoreData
import Foundation
import Observation

@MainActor
@Observable
final class SyncMonitor {
    enum Phase: Equatable {
        case idle
        case syncing
        case synced(Date)
        case failed(String)
        case localOnly(String)
    }

    let mode: StorageMode
    private(set) var phase: Phase

    @ObservationIgnored private var eventObserver: NSObjectProtocol?

    init(mode: StorageMode) {
        self.mode = mode
        switch mode {
        case .cloud:
            self.phase = .idle
        case .localFallback(let reason):
            self.phase = .localOnly(reason)
        case .inMemory:
            self.phase = .localOnly("临时内存存储")
        }
    }

    var isCloudMode: Bool {
        mode.isCloud
    }

    var isLocalOnly: Bool {
        if case .localFallback = mode { return true }
        if case .inMemory = mode { return true }
        return false
    }

    var fallbackReason: String? {
        if case .localFallback(let reason) = mode { return reason }
        return nil
    }

    var title: String {
        switch mode {
        case .localFallback:
            return "本地存储（iCloud 暂不可用）"
        case .inMemory:
            return "临时内存存储"
        case .cloud:
            switch phase {
            case .idle: return "iCloud 同步已就绪"
            case .syncing: return "正在与 iCloud 同步…"
            case .synced: return "已与 iCloud 同步"
            case .failed: return "iCloud 同步遇到问题"
            case .localOnly: return "本地存储"
            }
        }
    }

    var detail: String {
        switch mode {
        case .localFallback(let reason):
            return "当前数据只保存在本机，未上传 iCloud。"
                + (reason.isEmpty ? "" : "\n原因：\(reason)")
        case .inMemory:
            return "仅供预览或测试，退出后数据不会保留。"
        case .cloud:
            switch phase {
            case .idle:
                return "打开 App 或从后台返回时会自动与 iCloud 同步，修改会先保存在本机。"
            case .syncing:
                return "正在交换本地与 iCloud 的改动，离线时也可以继续使用。"
            case .synced(let date):
                return "上次同步：\(PlannerFormat.timeLabel(date))。本地优先，离线可用。"
            case .failed(let message):
                return "上次同步未完成：\(message)。数据仍保存在本机，下次打开 App 会重试。"
            case .localOnly:
                return ""
            }
        }
    }

    var symbolName: String {
        switch mode {
        case .localFallback: return "externaldrive.fill.badge.exclamationmark"
        case .inMemory: return "memorychip"
        case .cloud:
            switch phase {
            case .idle: return "icloud"
            case .syncing: return "arrow.triangle.2.circlepath.icloud"
            case .synced: return "checkmark.icloud.fill"
            case .failed: return "exclamationmark.icloud.fill"
            case .localOnly: return "icloud.slash"
            }
        }
    }

    /// Observes the CloudKit events emitted by the persistent container that
    /// backs SwiftData. It cannot force a pull; SwiftData/CloudKit starts its
    /// automatic sync at launch and on remote-change pushes.
    func start() {
        guard mode.isCloud, eventObserver == nil else { return }
        eventObserver = NotificationCenter.default.addObserver(
            forName: NSPersistentCloudKitContainer.eventChangedNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let event = notification.userInfo?[
                NSPersistentCloudKitContainer.eventNotificationUserInfoKey
            ] as? NSPersistentCloudKitContainer.Event else { return }
            Task { @MainActor [weak self] in
                self?.handle(event: event)
            }
        }
    }

    private func handle(event: NSPersistentCloudKitContainer.Event) {
        if event.endDate == nil {
            phase = .syncing
            return
        }
        if event.succeeded {
            phase = .synced(event.endDate ?? Date())
        } else if let error = event.error {
            phase = .failed(error.localizedDescription)
        } else {
            phase = .failed("未知错误")
        }
    }

}
