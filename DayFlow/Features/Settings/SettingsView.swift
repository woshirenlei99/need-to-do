import SwiftData
import SwiftUI
import UIKit

@MainActor
struct SettingsView: View {
    @Environment(NotificationCoordinator.self) private var notifications
    @Environment(SyncMonitor.self) private var syncMonitor
    @Environment(TaskRepository.self) private var repository
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL

    @AppStorage(SettingsKeys.defaultReminderMinutes) private var defaultReminderMinutes = 5
    @AppStorage(SettingsKeys.speechRemindersEnabled) private var speechRemindersEnabled = false
    @Query private var customTags: [PlannerTag]

    @State private var showTagManager = false
    @State private var showCloudHelp = false

    private var reminderBinding: Binding<Int> {
        Binding(
            get: { min(max(defaultReminderMinutes, 0), 10080) },
            set: { defaultReminderMinutes = min(max($0, 0), 10080) }
        )
    }

    private var tagSummary: String {
        "\(TagCatalog.builtIns.count) 个默认 · \(customTags.count) 个自定义"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header
                    syncSection
                    reminderSection
                    voiceSection
                    apiSection
                    tagsSection
                    aboutSection
                }
                .padding(.horizontal, AppMetrics.pagePadding)
                .padding(.top, 10)
                .padding(.bottom, 38)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color.appBackground.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showTagManager) {
                TagManagerView()
            }
            .sheet(isPresented: $showCloudHelp) {
                CloudSetupHelpView()
            }
            .task {
                await notifications.refreshAuthorizationStatus()
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    Task { await notifications.refreshAuthorizationStatus() }
                }
            }
        }
    }

    // MARK: - Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("SETTINGS")
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .tracking(2.4)
                .foregroundStyle(Color.brand)
            Text("设置")
                .font(.system(size: 34, weight: .bold, design: .rounded))
                .foregroundStyle(Color.ink)
            Text("提醒、语音与同步，都按你的习惯来。")
                .font(.system(size: 14, weight: .medium, design: .rounded))
                .foregroundStyle(Color.secondaryInk)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, 2)
    }

    // MARK: - iCloud

    private var syncSection: some View {
        SettingsCard {
            HStack(alignment: .top, spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(syncMonitor.isLocalOnly ? Color.warning.opacity(0.15) : Color.brandSoft)
                        .frame(width: 44, height: 44)
                    Image(systemName: syncMonitor.symbolName)
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(syncMonitor.isLocalOnly ? Color.warning : Color.brand)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(syncMonitor.title)
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.ink)
                    Text(syncMonitor.detail)
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(Color.secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }

            if syncMonitor.isLocalOnly {
                Button {
                    showCloudHelp = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "book.closed.fill")
                        Text("查看 iCloud 配置步骤")
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .bold))
                    }
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.brand)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color.brandSoft)
                    )
                }
                .buttonStyle(.plain)
            } else {
                HStack(spacing: 8) {
                    Image(systemName: "lock.shield.fill")
                        .foregroundStyle(Color.success)
                    Text("本地优先 · 离线可用 · 打开 App 时自动同步")
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(Color.secondaryInk)
                }
            }
        }
    }

    // MARK: - Reminders

    private var reminderSection: some View {
        SettingsCard {
            SettingsCardHeader(
                icon: "bell.badge.fill",
                title: "默认提醒",
                subtitle: "默认提前 5 分钟；每个任务仍可单独修改"
            )

            HStack(spacing: 10) {
                Text("提前")
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.ink)
                TextField("5", value: reminderBinding, format: .number)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
                    .font(.system(size: 21, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.ink)
                    .frame(width: 78)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color.surfaceRaised)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(Color.hairline, lineWidth: 1)
                    )
                    .accessibilityLabel("新任务默认提前分钟数")
                Text("分钟")
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.ink)
                Spacer(minLength: 0)
            }

            HStack(spacing: 8) {
                Text("快捷")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.tertiaryInk)
                ForEach([5, 10, 15, 30], id: \.self) { minutes in
                    Button {
                        defaultReminderMinutes = minutes
                    } label: {
                        Text("\(minutes)")
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                            .foregroundStyle(
                                defaultReminderMinutes == minutes ? Color.white : Color.secondaryInk
                            )
                            .frame(minWidth: 40)
                            .padding(.vertical, 6)
                            .background(
                                Capsule(style: .continuous)
                                    .fill(
                                        defaultReminderMinutes == minutes
                                            ? Color.brand
                                            : Color.surfaceRaised
                                    )
                            )
                            .overlay(
                                Capsule(style: .continuous)
                                    .stroke(Color.hairline, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("提前 \(minutes) 分钟")
                }
                Spacer(minLength: 0)
            }

            Text("0 表示准点提醒；可输入 0–10080 分钟。已有任务不受修改影响。")
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(Color.tertiaryInk)
                .fixedSize(horizontal: false, vertical: true)

            Divider().overlay(Color.hairline)

            HStack(spacing: 10) {
                Image(systemName: notifications.isAuthorized ? "bell.fill" : "bell.slash.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(notifications.isAuthorized ? Color.success : Color.warning)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text("系统通知权限")
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.ink)
                    Text(notifications.statusDescription)
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(Color.secondaryInk)
                }
                Spacer(minLength: 0)
                notificationAction
            }

            if let error = notifications.lastScheduleError {
                Text("提醒排程未完全成功：\(error)")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.danger)
            }
        }
    }

    @ViewBuilder
    private var notificationAction: some View {
        switch notifications.authorizationStatus {
        case .notDetermined:
            Button("开启通知") {
                Task {
                    let granted = await notifications.requestAuthorizationIfNeeded()
                    if granted {
                        repository.refreshReminders(requestPermission: false)
                    }
                }
            }
            .font(.system(size: 13, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .padding(.horizontal, 13)
            .padding(.vertical, 8)
            .background(Capsule(style: .continuous).fill(Color.brand))
            .buttonStyle(.plain)
        case .denied:
            Button("去系统设置") {
                openSystemSettings()
            }
            .font(.system(size: 13, weight: .bold, design: .rounded))
            .foregroundStyle(Color.brand)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Capsule(style: .continuous).fill(Color.brandSoft))
            .buttonStyle(.plain)
        default:
            Text("已开启")
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .foregroundStyle(Color.success)
        }
    }

    private func openSystemSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) {
            openURL(url)
        }
    }

    // MARK: - Voice mode

    private var voiceSection: some View {
        SettingsCard {
            SettingsCardHeader(
                icon: "speaker.wave.2.fill",
                title: "语音模式",
                subtitle: "AVSpeechSynthesizer 播报 · 只读任务标题"
            )
            Toggle(isOn: $speechRemindersEnabled) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("播报任务标题")
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.ink)
                    Text("App 在前台收到提醒时朗读；后台仍使用通知横幅和提示音。开启后仍需先允许系统通知。")
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(Color.secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .tint(Color.brand)
            .accessibilityHint("开启后只朗读任务标题")
        }
    }

    // MARK: - AI keys

    private var apiSection: some View {
        SettingsCard {
            SettingsCardHeader(
                icon: "waveform.badge.magnifyingglass",
                title: "AI 语音录入",
                subtitle: "Groq Whisper 转写 → DeepSeek 解析 → 你确认后写入"
            )

            APIKeyRow(
                title: "Groq API Key",
                subtitle: "语音转文字 · \(SettingsKeys.groqModel)",
                placeholder: "gsk_…",
                account: SettingsKeys.groqKeychainAccount
            )

            Divider().overlay(Color.hairline)

            APIKeyRow(
                title: "DeepSeek API Key",
                subtitle: "结构化任务解析 · \(SettingsKeys.deepSeekModel)",
                placeholder: "sk-…",
                account: SettingsKeys.deepSeekKeychainAccount
            )

            VStack(alignment: .leading, spacing: 5) {
                Label("密钥只保存在本机 Keychain，不写入项目或 iCloud。", systemImage: "key.fill")
                Label("Groq Whisper 免费档约 28,800 秒音频/天（约 8 小时）；额度以 Groq 官方为准。", systemImage: "gauge.with.dots.needle.50percent")
            }
            .font(.system(size: 11, weight: .medium, design: .rounded))
            .foregroundStyle(Color.tertiaryInk)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Tags

    private var tagsSection: some View {
        Button {
            showTagManager = true
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.brandSoft)
                        .frame(width: 44, height: 44)
                    Image(systemName: "tag.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Color.brand)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text("标签管理")
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.ink)
                    Text(tagSummary)
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(Color.secondaryInk)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Color.tertiaryInk)
            }
            .padding(16)
            .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .paperSurface(cornerRadius: 22)
        }
        .buttonStyle(SoftPressButtonStyle())
        .accessibilityHint("新增或删除自定义标签")
    }

    // MARK: - About

    private var aboutSection: some View {
        SettingsCard {
            SettingsCardHeader(
                icon: "info.circle.fill",
                title: "关于日序",
                subtitle: nil
            )

            infoRow(title: "版本", value: "1.0 · 自用离线优先版")
            infoRow(title: "数据", value: "SwiftData + CloudKit 私有数据库")
            infoRow(title: "提醒", value: "UNCalendarNotificationTrigger")
            infoRow(title: "AI 模型", value: "\(SettingsKeys.groqModel) · \(SettingsKeys.deepSeekModel)")

            Text("所有 AI 解析结果都会先进入审核页，只有你点“确认写入”才会成为任务。任务数据默认保存在本机；iCloud 同步需要你在 Xcode 配置自己的开发者团队与容器。")
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(Color.tertiaryInk)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func infoRow(title: String, value: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(title)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(Color.secondaryInk)
                .frame(width: 64, alignment: .leading)
            Text(value)
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .foregroundStyle(Color.ink)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }
}

// MARK: - Shared card pieces

@MainActor
private struct SettingsCard<Content: View>: View {
    let content: () -> Content

    init(@ViewBuilder content: @escaping () -> Content) {
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .paperSurface(cornerRadius: 22)
    }
}

@MainActor
private struct SettingsCardHeader: View {
    let icon: String
    let title: String
    let subtitle: String?

    var body: some View {
        HStack(alignment: .top, spacing: 11) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Color.brand)
                .frame(width: 24, height: 24)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.ink)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(Color.secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
        }
    }
}

@MainActor
private struct APIKeyRow: View {
    let title: String
    let subtitle: String
    let placeholder: String
    let account: String

    @State private var value = ""
    @State private var didLoad = false
    @State private var isStored = false
    @State private var isRevealed = false
    @State private var feedback: String?
    @State private var feedbackIsError = false

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.ink)
                    Text(subtitle)
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(Color.secondaryInk)
                }
                Spacer(minLength: 0)
                Text(isStored ? "已保存" : "未设置")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundStyle(isStored ? Color.success : Color.tertiaryInk)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        Capsule(style: .continuous)
                            .fill(isStored ? Color.success.opacity(0.12) : Color.surfaceRaised)
                    )
            }

            HStack(spacing: 8) {
                Group {
                    if isRevealed {
                        TextField(placeholder, text: $value)
                    } else {
                        SecureField(placeholder, text: $value)
                    }
                }
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.system(size: 13, weight: .medium, design: .monospaced))
                .foregroundStyle(Color.ink)
                .padding(.horizontal, 11)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.surfaceRaised)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(Color.hairline, lineWidth: 1)
                )

                Button {
                    isRevealed.toggle()
                } label: {
                    Image(systemName: isRevealed ? "eye.slash.fill" : "eye.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color.secondaryInk)
                        .frame(width: 34, height: 38)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isRevealed ? "隐藏 \(title)" : "显示 \(title)")
            }

            HStack(spacing: 8) {
                Button("保存") {
                    saveKey()
                }
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(Capsule(style: .continuous).fill(Color.brand))
                .buttonStyle(.plain)

                if isStored {
                    Button("清除") {
                        clearKey()
                    }
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.danger)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 7)
                    .buttonStyle(.plain)
                }

                if let feedback {
                    Text(feedback)
                        .font(.system(size: 10, weight: .medium, design: .rounded))
                        .foregroundStyle(feedbackIsError ? Color.danger : Color.success)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
            }
        }
        .onAppear {
            loadKeyIfNeeded()
        }
    }

    private func loadKeyIfNeeded() {
        guard !didLoad else { return }
        didLoad = true
        let stored = KeychainStore.shared.read(account: account) ?? ""
        value = stored
        isStored = !stored.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func saveKey() {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            feedback = "请先输入 API Key"
            feedbackIsError = true
            return
        }
        do {
            try KeychainStore.shared.save(trimmed, account: account)
            value = trimmed
            isStored = true
            feedback = "已保存到 Keychain"
            feedbackIsError = false
        } catch {
            feedback = error.localizedDescription
            feedbackIsError = true
        }
    }

    private func clearKey() {
        do {
            try KeychainStore.shared.delete(account: account)
            value = ""
            isStored = false
            feedback = "已清除"
            feedbackIsError = false
        } catch {
            feedback = error.localizedDescription
            feedbackIsError = true
        }
    }
}

// MARK: - Cloud setup help

@MainActor
private struct CloudSetupHelpView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(SyncMonitor.self) private var syncMonitor

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("让 iCloud 同步生效")
                        .font(.system(size: 25, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.ink)
                    Text(syncMonitor.title)
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.brand)
                    if let reason = syncMonitor.fallbackReason, !reason.isEmpty {
                        Text("系统返回：\(reason)")
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .foregroundStyle(Color.secondaryInk)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    helpStep(
                        number: "1",
                        title: "在 Xcode 选择签名团队",
                        detail: "打开 DayFlow.xcodeproj，选择 DayFlow target → Signing & Capabilities，选择你的 Apple Developer Team。CloudKit 需要付费开发者账号；没有时 App 会自动退回本地存储，功能仍可用但不会跨设备同步。"
                    )
                    helpStep(
                        number: "2",
                        title: "替换成你自己的 Bundle ID 与容器",
                        detail: "默认 Bundle ID 是 com.personal.dayflow，CloudKit 容器是 iCloud.com.personal.dayflow。把它们改成你账号下创建的唯一 ID，并同步修改 DayFlow/DayFlow.entitlements 中的容器标识。"
                    )
                    helpStep(
                        number: "3",
                        title: "确认三项能力",
                        detail: "iCloud → CloudKit；Push Notifications；Background Modes → Remote notifications。SwiftData 依靠 CloudKit 的静默推送在另一台设备修改后自动刷新。"
                    )
                    helpStep(
                        number: "4",
                        title: "首次运行并部署 schema",
                        detail: "用同一 iCloud 账号的 Debug 构建运行一次，让开发环境创建 schema；再到 CloudKit Console 把开发环境部署到 Production，Release 构建才能使用。"
                    )
                    helpStep(
                        number: "5",
                        title: "日常使用",
                        detail: "打开 App 或从后台返回时，SwiftData 会自动与 iCloud 私有数据库同步；所有改动先保存在本机，离线也能正常使用。"
                    )
                }
                .padding(20)
            }
            .background(Color.appBackground.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                        .fontWeight(.semibold)
                        .foregroundStyle(Color.brand)
                }
            }
        }
    }

    private func helpStep(number: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(number)
                .font(.system(size: 13, weight: .heavy, design: .rounded))
                .foregroundStyle(.white)
                .frame(width: 26, height: 26)
                .background(Circle().fill(Color.brand))
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.ink)
                Text(detail)
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .paperSurface(cornerRadius: 18)
    }
}
