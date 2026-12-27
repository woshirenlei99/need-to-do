import SwiftData
import SwiftUI

/// The core page: date hero, five priority lanes, the permanent-task lane and
/// the five-column hourly timeline. All editing and completion flows route
/// through this view so the rest of the screen stays a pure function of SwiftData.
@MainActor
struct DayView: View {
    @Environment(AppState.self) private var appState
    @Environment(TaskRepository.self) private var repository
    @Environment(SyncMonitor.self) private var syncMonitor
    @Query private var tasks: [PlannerTask]
    @Query private var permanentTasks: [PermanentTask]
    @Query private var customTags: [PlannerTag]

    @State private var editorRoute: TaskEditorRoute?
    @State private var showVoiceCapture = false
    @State private var showCompleted = false

    private var calendar: Calendar { .planner }

    private var selectedDate: Date {
        calendar.dayStart(for: appState.selectedDate)
    }

    private var isToday: Bool {
        calendar.isDateInToday(selectedDate)
    }

    // After a context.delete, SwiftUI can briefly re-render with the invalidated
    // model still present in @Query. Never read attributes from those instances.
    private var liveTasks: [PlannerTask] {
        tasks.filter { $0.modelContext != nil && !$0.isDeleted }
    }

    private var livePermanentTasks: [PermanentTask] {
        permanentTasks.filter { $0.modelContext != nil && !$0.isDeleted }
    }

    private var liveTagDefinitions: [TagDefinition] {
        TagCatalog.all(custom: customTags.filter { $0.modelContext != nil && !$0.isDeleted })
    }

    private var pendingScheduledCount: Int {
        liveTasks.filter {
            !$0.isCompleted && calendar.isDate($0.date, inSameDayAs: selectedDate)
        }.count
    }

    private var pendingPermanentCount: Int {
        livePermanentTasks.filter {
            !$0.isCompleted(on: selectedDate, calendar: calendar)
        }.count
    }

    private var pendingCount: Int {
        pendingScheduledCount + pendingPermanentCount
    }

    private var completedScheduledCount: Int {
        liveTasks.filter {
            $0.isCompleted && calendar.isDate($0.date, inSameDayAs: selectedDate)
        }.count
    }

    private var completedPermanentCount: Int {
        livePermanentTasks.filter {
            $0.isCompleted(on: selectedDate, calendar: calendar)
        }.count
    }

    private var completedCount: Int {
        completedScheduledCount + completedPermanentCount
    }

    private var timedPendingCount: Int {
        let entries = ScheduleAssembler.dayEntries(
            date: selectedDate,
            tasks: liveTasks,
            permanents: livePermanentTasks,
            calendar: calendar
        )
        return TimelineBuilder.blocks(from: entries)
            .reduce(0) { $0 + $1.entries.count }
    }

    private var dateBinding: Binding<Date> {
        Binding(
            get: { appState.selectedDate },
            set: { newValue in
                appState.selectedDate = calendar.dayStart(for: newValue)
            }
        )
    }

    var body: some View {
        NavigationStack {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 16) {
                    topBar
                    hero
                    if syncMonitor.isLocalOnly {
                        localOnlyBanner
                    }
                    DayLanesView(
                        date: selectedDate,
                        tasks: liveTasks,
                        permanentTasks: livePermanentTasks,
                        tagDefinitions: liveTagDefinitions,
                        onAddScheduled: { priority in
                            editorRoute = .newScheduled(date: selectedDate, priority: priority)
                        },
                        onAddPermanent: {
                            editorRoute = .newPermanent
                        },
                        onEditScheduled: { task in
                            editorRoute = .editScheduled(task)
                        },
                        onEditPermanent: { task in
                            editorRoute = .editPermanent(task)
                        },
                        onCompleteScheduled: { task in
                            completeScheduled(task)
                        },
                        onCompletePermanent: { task in
                            completePermanent(task)
                        }
                    )
                    timelineSection
                    footerNote
                }
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
            .scrollDismissesKeyboard(.immediately)
            .background(Color.appBackground.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .sheet(item: $editorRoute) { route in
                TaskEditorHost(route: route)
            }
            .sheet(isPresented: $showVoiceCapture) {
                VoiceCaptureView()
            }
            .sheet(isPresented: $showCompleted) {
                CompletedTasksSheet(date: selectedDate)
            }
        }
    }

    // MARK: - Top bar

    private var topBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 7) {
                Image(systemName: "sun.max.fill")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Color.brand)
                VStack(alignment: .leading, spacing: 0) {
                    Text("日序")
                        .font(.system(size: 17, weight: .heavy, design: .rounded))
                        .foregroundStyle(Color.ink)
                    Text("DAYFLOW")
                        .font(.system(size: 8, weight: .heavy, design: .rounded))
                        .tracking(1.8)
                        .foregroundStyle(Color.tertiaryInk)
                }
            }

            Spacer(minLength: 0)

            Button {
                showVoiceCapture = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "waveform")
                        .font(.system(size: 13, weight: .bold))
                    Text("语音")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                }
                .foregroundStyle(Color.brand)
                .padding(.horizontal, 13)
                .frame(height: 36)
                .background(Capsule(style: .continuous).fill(Color.brandSoft))
                .overlay(
                    Capsule(style: .continuous)
                        .stroke(Color.brand.opacity(0.22), lineWidth: 1)
                )
            }
            .buttonStyle(SoftPressButtonStyle())
            .accessibilityLabel("AI 语音录入")
            .accessibilityHint("录制一句话，自动转写并解析成任务，确认后写入")

            Button {
                editorRoute = .newScheduled(date: selectedDate, priority: 3)
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Color.ink)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(Color.surface))
                    .overlay(Circle().stroke(Color.hairline, lineWidth: 1))
                    .shadow(color: Color.black.opacity(0.04), radius: 4, x: 0, y: 2)
            }
            .buttonStyle(SoftPressButtonStyle())
            .accessibilityLabel("添加定时任务")
        }
        .padding(.horizontal, AppMetrics.pagePadding)
    }

    // MARK: - Hero

    private var hero: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 8) {
                dayNavigationButton(systemName: "chevron.left", label: "前一天") {
                    shiftDay(-1)
                }

                DatePicker("选择日期", selection: dateBinding, displayedComponents: .date)
                    .labelsHidden()
                    .datePickerStyle(.compact)
                    .tint(Color.brand)
                    .accessibilityHint("从日历选择要查看的日期")

                dayNavigationButton(systemName: "chevron.right", label: "后一天") {
                    shiftDay(1)
                }

                Spacer(minLength: 0)

                if !isToday {
                    Button("回到今天") {
                        withAnimation(.snappy(duration: 0.24)) {
                            appState.goToToday()
                        }
                    }
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.brand)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 7)
                    .background(Capsule(style: .continuous).fill(Color.surface.opacity(0.8)))
                    .overlay(
                        Capsule(style: .continuous)
                            .stroke(Color.brand.opacity(0.22), lineWidth: 1)
                    )
                    .buttonStyle(.plain)
                }
            }

            HStack(alignment: .bottom, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(headlineEyebrow)
                        .font(.system(size: 11, weight: .heavy, design: .rounded))
                        .tracking(1.6)
                        .foregroundStyle(Color.brand)
                    Text(PlannerFormat.monthDay(selectedDate))
                        .font(.system(size: 34, weight: .heavy, design: .rounded))
                        .foregroundStyle(Color.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Text(heroSubtitle)
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .foregroundStyle(Color.secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)

                if completedCount > 0 {
                    Button {
                        showCompleted = true
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "checkmark.circle.fill")
                            Text("已完成 \(completedCount)")
                        }
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.success)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(Capsule(style: .continuous).fill(Color.surface.opacity(0.82)))
                        .overlay(
                            Capsule(style: .continuous)
                                .stroke(Color.success.opacity(0.22), lineWidth: 1)
                        )
                    }
                    .buttonStyle(SoftPressButtonStyle())
                    .accessibilityLabel("查看已完成任务 \(completedCount) 项")
                }
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color.brandSoft.opacity(0.94), Color.surface],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(Color.hairline.opacity(0.9), lineWidth: 1)
        )
        .overlay(alignment: .topTrailing) {
            Circle()
                .fill(Color.brand.opacity(0.07))
                .frame(width: 138, height: 138)
                .offset(x: 28, y: -38)
                .allowsHitTesting(false)
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .shadow(color: Color.black.opacity(0.045), radius: 12, x: 0, y: 5)
        .padding(.horizontal, AppMetrics.pagePadding)
    }

    private var headlineEyebrow: String {
        let weekday = PlannerFormat.weekdayShort(selectedDate, calendar: calendar)
        let year = calendar.component(.year, from: selectedDate)
        return isToday ? "今天 · \(weekday) · \(year)" : "\(weekday) · \(year)"
    }

    private var heroSubtitle: String {
        if pendingCount == 0 && completedCount == 0 {
            return "还没有安排。点上方 ＋ 添加第一项任务。"
        }
        if pendingCount == 0 {
            return "待办已全部完成，今天收工。"
        }
        let timedPart = timedPendingCount > 0 ? " · 时间轴上 \(timedPendingCount) 项" : ""
        return "\(pendingCount) 项待办\(timedPart)"
    }

    private func dayNavigationButton(
        systemName: String,
        label: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(Color.ink)
                .frame(width: 34, height: 34)
                .background(Circle().fill(Color.surface.opacity(0.82)))
                .overlay(Circle().stroke(Color.hairline, lineWidth: 1))
        }
        .buttonStyle(SoftPressButtonStyle())
        .accessibilityLabel(label)
    }

    private func shiftDay(_ offset: Int) {
        let target = calendar.day(after: selectedDate, by: offset)
        withAnimation(.snappy(duration: 0.24)) {
            appState.selectedDate = target
        }
    }

    private var localOnlyBanner: some View {
        Button {
            appState.selectedTab = .settings
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "icloud.slash.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.warning)
                VStack(alignment: .leading, spacing: 2) {
                    Text("iCloud 暂不可用 · 当前为本地模式")
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.ink)
                    Text("数据只保存在本机，离线仍可正常使用。点此查看配置说明。")
                        .font(.system(size: 10.5, weight: .medium, design: .rounded))
                        .foregroundStyle(Color.secondaryInk)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Color.tertiaryInk)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.warning.opacity(0.12))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Color.warning.opacity(0.22), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .padding(.horizontal, AppMetrics.pagePadding)
    }

    // MARK: - Timeline

    private var timelineSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .bottom, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("时间轴")
                        .font(.system(size: 22, weight: .heavy, design: .rounded))
                        .foregroundStyle(Color.ink)
                    Text("24 小时竖向网格 · 五列从左到右为优先级 5 → 1")
                        .font(.system(size: 11.5, weight: .medium, design: .rounded))
                        .foregroundStyle(Color.secondaryInk)
                }
                Spacer(minLength: 0)
                Text("\(timedPendingCount) 项")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.secondaryInk)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(Capsule(style: .continuous).fill(Color.surface))
                    .overlay(Capsule(style: .continuous).stroke(Color.hairline, lineWidth: 1))
            }

            DayTimelineView(
                date: selectedDate,
                tasks: liveTasks,
                permanents: livePermanentTasks
            )

            HStack(alignment: .top, spacing: 7) {
                Image(systemName: "rectangle.3.group.fill")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Color.tertiaryInk)
                    .padding(.top, 1)
                Text("同一优先级列内，时间重叠的任务合并在同一色块中分行显示，行序沿用上方的手动排序。拖动卡片可调整同区顺序，或拖到另一优先级更改优先级。")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.tertiaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, AppMetrics.pagePadding)
        .padding(.top, 4)
    }

    private var footerNote: some View {
        HStack(spacing: 6) {
            Image(systemName: "lock.shield.fill")
                .font(.system(size: 10, weight: .semibold))
            Text("改动先保存在本机；打开 App 时自动与 iCloud 同步。")
                .font(.system(size: 10.5, weight: .medium, design: .rounded))
        }
        .foregroundStyle(Color.tertiaryInk)
        .padding(.horizontal, AppMetrics.pagePadding)
    }

    // MARK: - Completion

    private func completeScheduled(_ task: PlannerTask) {
        guard task.modelContext != nil, !task.isDeleted else { return }
        let taskID = task.id
        let title = task.title
        let wasRecurring = task.recurrenceIntervalDays > 0
        var nextOccurrenceScheduled = false
        withAnimation(.snappy(duration: 0.24)) {
            nextOccurrenceScheduled = repository.setCompleted(task, completed: true)
        }
        let message: String
        if wasRecurring && nextOccurrenceScheduled {
            message = "已完成 · 下一次已自动排好"
        } else if wasRecurring {
            message = "已完成 · 这是最后一次重复"
        } else {
            message = "已完成「\(title)」"
        }
        appState.showToast(
            message,
            actionTitle: "撤销"
        ) {
            repository.setScheduledCompletion(taskID: taskID, completed: false)
        }
    }

    private func completePermanent(_ task: PermanentTask) {
        guard task.modelContext != nil, !task.isDeleted else { return }
        let taskID = task.id
        let day = selectedDate
        withAnimation(.snappy(duration: 0.24)) {
            repository.setCompleted(task, completed: true, on: day)
        }
        let message = calendar.isDateInToday(day)
            ? "今日已完成 · 明天会再次出现"
            : "已完成 \(PlannerFormat.monthDay(day, calendar: calendar)) 的常驻任务"
        appState.showToast(message, actionTitle: "撤销") {
            repository.setPermanentCompletion(taskID: taskID, completed: false, on: day)
        }
    }
}
