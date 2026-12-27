import SwiftData
import SwiftUI

/// Pure task editing form shared by the manual editor (presented through
/// `TaskEditorHost`) and the AI confirmation flow. It never touches SwiftData or
/// `TaskRepository`: all changes are written into a local `TaskDraft` and handed
/// back through `onSave`, while deletion is delegated to `onDelete`.
///
/// Public contract:
///   `TaskEditorView(draft:isKindLocked:onSave:onDelete:)`
@MainActor
struct TaskEditorView: View {
    private enum FocusedField: Hashable {
        case title
        case details
        case reminder
    }

    private let isKindLocked: Bool
    private let onSave: (TaskDraft) -> Void
    private let onDelete: (() -> Void)?

    @Environment(\.dismiss) private var dismiss
    @Query private var customTags: [PlannerTag]
    @FocusState private var focusedField: FocusedField?

    @State private var draft: TaskDraft
    @State private var reminderText: String
    @State private var showCalendarPicker = false
    @State private var showDeleteConfirmation = false

    init(
        draft: TaskDraft,
        isKindLocked: Bool = true,
        onSave: @escaping (TaskDraft) -> Void,
        onDelete: (() -> Void)? = nil
    ) {
        self.isKindLocked = isKindLocked
        self.onSave = onSave
        self.onDelete = onDelete

        let initial = TaskEditorView.sanitizedDraft(draft)
        _draft = State(initialValue: initial)
        _reminderText = State(initialValue: String(min(max(initial.reminderLeadMinutes, 0), 10080)))
    }

    // MARK: - Body

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    contentCard
                    scheduleCard
                    priorityCard
                    tagCard
                    if draft.kind == .scheduled {
                        recurrenceCard
                    }
                    reminderCard
                    if onDelete != nil {
                        deleteButton
                    }
                    footerHint
                }
                .padding(.horizontal, AppMetrics.pagePadding)
                .padding(.top, 12)
                .padding(.bottom, 28)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color.appBackground.ignoresSafeArea())
            .navigationTitle(navigationTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color.appBackground, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { cancelEditing() }
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.secondaryInk)
                        .accessibilityLabel("取消编辑")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { saveDraft() }
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .disabled(!canSave)
                        .accessibilityLabel("保存任务")
                }
            }
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("完成") { focusedField = nil }
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.brand)
                        .accessibilityLabel("收起键盘")
                }
            }
            .sheet(isPresented: $showCalendarPicker) {
                calendarPickerSheet
            }
            .alert("删除这个任务？", isPresented: $showDeleteConfirmation) {
                Button("删除", role: .destructive) { performDelete() }
                Button("取消", role: .cancel) {}
            } message: {
                Text(deleteConfirmationMessage)
            }
        }
        .tint(Color.brand)
        .environment(\.locale, Locale(identifier: "zh_CN"))
    }

    // MARK: - Task content

    private var contentCard: some View {
        EditorCard(title: "任务内容", systemImage: "square.and.pencil") {
            VStack(alignment: .leading, spacing: 12) {
                kindRow

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 4) {
                        Text("标题")
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundStyle(Color.secondaryInk)
                        Text("*")
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                            .foregroundStyle(Color.danger)
                            .accessibilityHidden(true)
                        Spacer(minLength: 4)
                        Text("必填")
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .foregroundStyle(Color.tertiaryInk)
                    }
                    TextField("例如：整理项目周报", text: $draft.title)
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.ink)
                        .focused($focusedField, equals: .title)
                        .submitLabel(.next)
                        .onSubmit { focusedField = .details }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 11)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(Color.surfaceRaised)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(
                                    focusedField == .title ? Color.brand : Color.hairline,
                                    lineWidth: focusedField == .title ? 1.5 : 1
                                )
                        )
                        .accessibilityLabel("任务标题")
                    if trimmedTitle.isEmpty {
                        Label("请填写任务标题后才能保存", systemImage: "exclamationmark.circle.fill")
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundStyle(Color.danger)
                            .accessibilityLabel("提示：请填写任务标题后才能保存")
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("备注（可选）")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.secondaryInk)
                    TextField("补充说明、步骤或备注", text: $draft.details, axis: .vertical)
                        .font(.system(size: 15, weight: .regular, design: .rounded))
                        .foregroundStyle(Color.ink)
                        .lineLimit(3...6)
                        .focused($focusedField, equals: .details)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 11)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(Color.surfaceRaised)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(
                                    focusedField == .details ? Color.brand : Color.hairline,
                                    lineWidth: focusedField == .details ? 1.5 : 1
                                )
                        )
                        .accessibilityLabel("备注")
                }
            }
        }
    }

    @ViewBuilder
    private var kindRow: some View {
        if isKindLocked {
            HStack(spacing: 8) {
                Text("任务类型")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.secondaryInk)
                Spacer(minLength: 4)
                HStack(spacing: 5) {
                    Image(systemName: draft.kind == .scheduled ? "clock.fill" : "sun.max.fill")
                        .font(.system(size: 11, weight: .bold))
                    Text(draft.kind.title)
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                }
                .foregroundStyle(Color.brand)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Capsule(style: .continuous).fill(Color.brandSoft))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(Color.surfaceRaised)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .stroke(Color.hairline, lineWidth: 1)
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("任务类型：\(draft.kind.title)，类型已锁定")
        } else {
            VStack(alignment: .leading, spacing: 6) {
                Text("任务类型")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.secondaryInk)
                Picker("任务类型", selection: kindBinding) {
                    ForEach(TaskKind.allCases) { kind in
                        Text(kind.title).tag(kind)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityLabel("任务类型")
                Text(kindHint)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.tertiaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var kindHint: String {
        switch draft.kind {
        case .scheduled:
            return "到点出现在当天时间轴，可设置整点时间段与重复。"
        case .permanent:
            return "每天自动出现，完成后当天隐藏，次日恢复。"
        }
    }

    // MARK: - Date and time

    private var scheduleCard: some View {
        EditorCard(title: "日期与时间", systemImage: "clock") {
            VStack(alignment: .leading, spacing: 12) {
                if draft.kind == .scheduled {
                    DatePicker(selection: startDateBinding, displayedComponents: .date) {
                        fieldLabel(dateFieldTitle)
                    }
                    .datePickerStyle(.compact)
                    .tint(Color.brand)
                    .accessibilityLabel(dateFieldTitle)
                    if draft.isRecurring {
                        Text("重复任务从该日期开始，结束日期在下方“重复”中设置。")
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundStyle(Color.tertiaryInk)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    permanentBanner
                    Toggle(isOn: hasTimeBinding) {
                        Text("设置时间段")
                            .font(.system(size: 15, weight: .semibold, design: .rounded))
                            .foregroundStyle(Color.ink)
                    }
                    .tint(Color.brand)
                    .accessibilityLabel("设置时间段")
                    if !draft.hasTime {
                        Text("不设置时间段时，常驻任务不占时间轴位置，也不能开启提醒。")
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundStyle(Color.tertiaryInk)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                if showsTimePickers {
                    hourRow
                    Text(timeSummary)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.secondaryInk)
                        .accessibilityLabel("当前时间段 \(timeSummary)")
                }

                calendarButton

                Text(calendarCaption)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.tertiaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var permanentBanner: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "sun.max.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.brand)
                .padding(.top, 1)
                .accessibilityHidden(true)
            Text("每天自动出现，完成后当天隐藏，次日恢复")
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(Color.ink)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.brandSoft)
        )
        .accessibilityElement(children: .combine)
    }

    private func fieldLabel(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 15, weight: .semibold, design: .rounded))
            .foregroundStyle(Color.ink)
    }

    private var hourRow: some View {
        HStack(alignment: .bottom, spacing: 10) {
            HourMenuField(
                title: "开始",
                hour: startHourBinding,
                hours: Array(0...23),
                accessibilityTitle: "开始时间"
            )
            Image(systemName: "arrow.right")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(Color.tertiaryInk)
                .padding(.bottom, 15)
                .accessibilityHidden(true)
            HourMenuField(
                title: "结束",
                hour: endHourBinding,
                hours: Array((draft.startHour + 1)...24),
                accessibilityTitle: "结束时间"
            )
        }
    }

    private var calendarButton: some View {
        Button {
            focusedField = nil
            showCalendarPicker = true
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "calendar.badge.clock")
                    .font(.system(size: 14, weight: .bold))
                Text("从系统日历选择时段")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .bold))
            }
            .foregroundStyle(Color.brand)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.brandSoft)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(Color.brand.opacity(0.28), lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(SoftPressButtonStyle())
        .accessibilityLabel("从系统日历选择时段")
        .accessibilityHint("打开系统日历，查看当天日程并选择整点起止时间；不会写入系统日历")
    }

    private var calendarPickerSheet: some View {
        CalendarSlotPickerView(
            date: draft.date,
            initialStartHour: showsTimePickers ? draft.startHour : 9,
            initialEndHour: showsTimePickers ? draft.endHour : 10
        ) { startHour, endHour in
            applyCalendarSlot(startHour: startHour, endHour: endHour)
        }
    }

    private var calendarCaption: String {
        if draft.kind == .permanent {
            return "常驻任务按 \(PlannerFormat.fullDay(draft.date)) 的系统日程挑选时段，所选时段每天生效。仅查看，不会写入或上传日历。"
        }
        return "仅查看所选日期的系统日历，不会写入或上传日程。"
    }

    // MARK: - Priority

    private var priorityCard: some View {
        EditorCard(title: "优先级", systemImage: "flag.fill") {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 6) {
                    ForEach(PriorityPalette.priorities, id: \.self) { priority in
                        priorityButton(priority)
                    }
                }
                Text("数字越大越优先：P5 紧要 → P1 随手；同优先级按手动排序排列。")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.tertiaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func priorityButton(_ priority: Int) -> some View {
        let theme = PriorityPalette.theme(for: priority)
        let isSelected = draft.priority == priority
        return Button {
            draft.priority = priority
        } label: {
            VStack(spacing: 5) {
                ZStack(alignment: .topTrailing) {
                    PriorityGem(priority: priority, size: 30)
                    if isSelected {
                        ZStack {
                            Circle()
                                .fill(theme.color)
                                .frame(width: 16, height: 16)
                            Image(systemName: "checkmark")
                                .font(.system(size: 8, weight: .heavy))
                                .foregroundStyle(.white)
                        }
                        .overlay(Circle().stroke(Color.surface, lineWidth: 1.5))
                        .offset(x: 7, y: -7)
                    }
                }
                Text(theme.name)
                    .font(.system(size: 11, weight: isSelected ? .heavy : .semibold, design: .rounded))
                    .foregroundStyle(isSelected ? Color.ink : Color.secondaryInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 9)
            .padding(.horizontal, 2)
            .background(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(isSelected ? theme.softColor : Color.surfaceRaised)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .stroke(isSelected ? theme.color : Color.hairline, lineWidth: isSelected ? 2 : 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        }
        .buttonStyle(SoftPressButtonStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("优先级 \(priority)，\(theme.name)")
        .accessibilityValue(isSelected ? "已选中" : "未选中")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    // MARK: - Tags

    private var allTags: [TagDefinition] {
        TagCatalog.all(custom: customTags)
    }

    private var tagColumns: [GridItem] {
        [GridItem(.adaptive(minimum: 88), spacing: 8, alignment: .leading)]
    }

    private var knownSelectedCount: Int {
        allTags.filter { draft.tagIDs.contains($0.id) }.count
    }

    private var tagCard: some View {
        EditorCard(title: "标签", systemImage: "tag.fill") {
            VStack(alignment: .leading, spacing: 10) {
                if allTags.isEmpty {
                    Text("暂无可用标签，可在设置中管理标签。")
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(Color.secondaryInk)
                } else {
                    LazyVGrid(columns: tagColumns, alignment: .leading, spacing: 8) {
                        ForEach(allTags) { tag in
                            tagButton(tag)
                        }
                    }
                }
                HStack(spacing: 5) {
                    Image(systemName: "gearshape")
                        .font(.system(size: 10, weight: .semibold))
                        .accessibilityHidden(true)
                    Text("可在设置中管理标签")
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                    Spacer(minLength: 0)
                    if knownSelectedCount > 0 {
                        Text("已选 \(knownSelectedCount) 个")
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundStyle(Color.secondaryInk)
                    }
                }
                .foregroundStyle(Color.tertiaryInk)
            }
        }
    }

    private func tagButton(_ tag: TagDefinition) -> some View {
        let isSelected = draft.tagIDs.contains(tag.id)
        let color = Color(hex: tag.colorHex)
        return Button {
            toggleTag(tag.id)
        } label: {
            HStack(spacing: 5) {
                Circle()
                    .fill(color)
                    .frame(width: 6, height: 6)
                    .accessibilityHidden(true)
                Text(tag.name)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .lineLimit(1)
                    .foregroundStyle(Color.ink)
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 8, weight: .heavy))
                        .foregroundStyle(color)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(minHeight: 36)
            .background(
                Capsule(style: .continuous)
                    .fill(color.opacity(isSelected ? 0.24 : 0.11))
            )
            .overlay(
                Capsule(style: .continuous)
                    .stroke(isSelected ? color : Color.hairline.opacity(0.85), lineWidth: isSelected ? 1.8 : 1)
            )
            .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(SoftPressButtonStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tag.name)
        .accessibilityValue(isSelected ? "已选中" : "未选中")
        .accessibilityHint(tag.isBuiltIn ? "点按选择或取消标签" : "自定义标签，点按选择或取消")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private func toggleTag(_ id: UUID) {
        if let index = draft.tagIDs.firstIndex(of: id) {
            draft.tagIDs.remove(at: index)
        } else {
            draft.tagIDs.append(id)
        }
    }

    // MARK: - Recurrence

    private var recurrenceCard: some View {
        EditorCard(title: "重复", systemImage: "repeat") {
            VStack(alignment: .leading, spacing: 12) {
                Toggle(isOn: recurrenceBinding) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("重复任务")
                            .font(.system(size: 15, weight: .semibold, design: .rounded))
                            .foregroundStyle(Color.ink)
                        Text("按固定间隔自动生成下一次")
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundStyle(Color.tertiaryInk)
                    }
                }
                .tint(Color.brand)
                .accessibilityLabel("重复任务")

                if draft.isRecurring {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("重复频率")
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundStyle(Color.secondaryInk)
                        Picker("重复频率", selection: recurrenceIntervalBinding) {
                            ForEach(RecurrenceInterval.allCases) { interval in
                                Text(interval.title).tag(interval)
                            }
                        }
                        .pickerStyle(.segmented)
                        .accessibilityLabel("重复频率")
                        Text("\(selectedRecurrenceInterval.detail)重复一次。")
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundStyle(Color.tertiaryInk)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        DatePicker(selection: startDateBinding, displayedComponents: .date) {
                            fieldLabel("开始日期")
                        }
                        .datePickerStyle(.compact)
                        .tint(Color.brand)
                        .accessibilityLabel("重复开始日期")

                        DatePicker(selection: recurrenceEndDateBinding, in: recurrenceEndRange, displayedComponents: .date) {
                            fieldLabel("结束日期")
                        }
                        .datePickerStyle(.compact)
                        .tint(Color.brand)
                        .accessibilityLabel("重复结束日期")
                    }

                    if let error = recurrenceValidationError {
                        Label(error, systemImage: "exclamationmark.circle.fill")
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundStyle(Color.danger)
                            .accessibilityLabel("提示：\(error)")
                    }

                    HStack(alignment: .top, spacing: 7) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color.brand)
                            .padding(.top, 1)
                            .accessibilityHidden(true)
                        Text("完成后自动生成下一次，完成项隐藏到下一次出现")
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .foregroundStyle(Color.secondaryInk)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color.surfaceRaised)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(Color.hairline, lineWidth: 1)
                    )
                }
            }
        }
    }

    private var selectedRecurrenceInterval: RecurrenceInterval {
        RecurrenceInterval(rawValue: draft.recurrenceIntervalDays) ?? .daily
    }

    // MARK: - Reminder

    private var reminderCard: some View {
        EditorCard(title: "提醒", systemImage: "bell.fill") {
            VStack(alignment: .leading, spacing: 12) {
                Toggle(isOn: reminderEnabledBinding) {
                    Text("开启提醒")
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(canRemind ? Color.ink : Color.tertiaryInk)
                }
                .tint(Color.brand)
                .disabled(!canRemind)
                .accessibilityLabel("开启提醒")

                if !canRemind {
                    HStack(alignment: .top, spacing: 7) {
                        Image(systemName: "info.circle.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color.secondaryInk)
                            .padding(.top, 1)
                            .accessibilityHidden(true)
                        Text("设置时间段之后才能提醒")
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundStyle(Color.secondaryInk)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color.surfaceRaised)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(Color.hairline, lineWidth: 1)
                    )
                } else if draft.reminderEnabled {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            Text("提前")
                                .font(.system(size: 14, weight: .semibold, design: .rounded))
                                .foregroundStyle(Color.ink)
                            TextField("5", text: reminderTextBinding)
                                .font(.system(size: 17, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .multilineTextAlignment(.center)
                                .foregroundStyle(Color.ink)
                                .keyboardType(.numberPad)
                                .textFieldStyle(.plain)
                                .focused($focusedField, equals: .reminder)
                                .frame(width: 70, height: 42)
                                .background(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(Color.surfaceRaised)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .stroke(
                                            focusedField == .reminder ? Color.brand : Color.hairline,
                                            lineWidth: focusedField == .reminder ? 1.5 : 1
                                        )
                                )
                                .accessibilityLabel("提前提醒分钟数")
                                .accessibilityValue("\(draft.reminderLeadMinutes) 分钟")
                            Text("分钟")
                                .font(.system(size: 14, weight: .semibold, design: .rounded))
                                .foregroundStyle(Color.ink)
                            Spacer(minLength: 0)
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            Text("快捷")
                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                                .foregroundStyle(Color.tertiaryInk)
                            HStack(spacing: 6) {
                                ForEach(Self.reminderPresets, id: \.self) { minutes in
                                    reminderPresetButton(minutes)
                                }
                                Spacer(minLength: 0)
                            }
                        }
                        Text("0 = 准点提醒；最多可提前 10080 分钟（7 天），留空按 5 分钟保存。")
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundStyle(Color.tertiaryInk)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    Text("提醒已关闭；开启后可在任务开始前收到本地通知。")
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(Color.tertiaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private static let reminderPresets = [5, 10, 15, 30]

    private func reminderPresetButton(_ minutes: Int) -> some View {
        let isSelected = Int(reminderText) == minutes
        return Button {
            reminderText = String(minutes)
            draft.reminderLeadMinutes = minutes
            if focusedField == .reminder {
                focusedField = nil
            }
        } label: {
            Text("\(minutes) 分钟")
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(isSelected ? Color.brand : Color.secondaryInk)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    Capsule(style: .continuous)
                        .fill(isSelected ? Color.brandSoft : Color.surfaceRaised)
                )
                .overlay(
                    Capsule(style: .continuous)
                        .stroke(isSelected ? Color.brand : Color.hairline, lineWidth: isSelected ? 1.5 : 1)
                )
                .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(SoftPressButtonStyle())
        .accessibilityLabel("提前 \(minutes) 分钟")
        .accessibilityValue(isSelected ? "已选中" : "未选中")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    // MARK: - Delete and footer

    private var deleteButton: some View {
        Button(role: .destructive) {
            focusedField = nil
            showDeleteConfirmation = true
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "trash.fill")
                    .font(.system(size: 13, weight: .bold))
                Text("删除任务")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
            }
            .foregroundStyle(Color.danger)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.danger.opacity(0.10))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Color.danger.opacity(0.28), lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(SoftPressButtonStyle())
        .accessibilityLabel("删除任务")
        .accessibilityHint("删除前会再次确认")
    }

    private var footerHint: some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: "info.circle")
                .font(.system(size: 11, weight: .semibold))
                .padding(.top, 1)
                .accessibilityHidden(true)
            Text("时间只支持整点；保存后会在日视图中按优先级显示。所有提醒设置仅作用于当前任务。")
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .foregroundStyle(Color.tertiaryInk)
        .padding(.horizontal, 4)
    }

    private var deleteConfirmationMessage: String {
        let name = trimmedTitle
        if name.isEmpty {
            return "删除后无法恢复。"
        }
        return "删除后无法恢复，确定要删除“\(name)”吗？"
    }

    // MARK: - Derived state

    private var trimmedTitle: String {
        draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canRemind: Bool {
        draft.kind == .scheduled || draft.hasTime
    }

    private var showsTimePickers: Bool {
        draft.kind == .scheduled || draft.hasTime
    }

    private var dateFieldTitle: String {
        draft.kind == .scheduled && draft.isRecurring ? "开始日期" : "日期"
    }

    private var timeSummary: String {
        let start = min(max(draft.startHour, 0), 23)
        let end = min(max(draft.endHour, start + 1), 24)
        return "\(PlannerFormat.hourRange(start, end)) · 共 \(end - start) 小时"
    }

    private var navigationTitle: String {
        if isKindLocked {
            return "编辑任务"
        }
        return draft.kind == .scheduled ? "新建定时任务" : "新建常驻任务"
    }

    private var canSave: Bool {
        draft.isValid && recurrenceValidationError == nil
    }

    private var recurrenceValidationError: String? {
        guard draft.kind == .scheduled, draft.isRecurring else { return nil }
        guard let end = draft.recurrenceEndDate else { return nil }
        let calendar = Calendar.planner
        if calendar.dayStart(for: end) < calendar.dayStart(for: draft.date) {
            return "结束日期不能早于开始日期"
        }
        return nil
    }

    private var recurrenceEndDateValue: Date {
        let calendar = Calendar.planner
        let start = calendar.dayStart(for: draft.date)
        let fallback = calendar.day(after: start, by: 30)
        guard let end = draft.recurrenceEndDate else { return fallback }
        return max(calendar.dayStart(for: end), start)
    }

    private var recurrenceEndRange: PartialRangeFrom<Date> {
        Calendar.planner.dayStart(for: draft.date)...
    }

    // MARK: - Bindings

    private var kindBinding: Binding<TaskKind> {
        Binding(get: { draft.kind }, set: { newValue in
            guard !isKindLocked, newValue != draft.kind else { return }
            applyKind(newValue)
        })
    }

    private func applyKind(_ newKind: TaskKind) {
        draft.kind = newKind
        switch newKind {
        case .scheduled:
            // A timeless permanent draft carries placeholder hours that were
            // never shown to the user. When it becomes a scheduled task, apply
            // the same fresh-scheduled defaults the new-task route uses.
            let wasTimeless = !draft.hasTime
            draft.hasTime = true
            if wasTimeless {
                let startHour = TaskEditorDraftFactory.defaultStartHour(for: draft.date)
                draft.startHour = startHour
                draft.endHour = min(24, startHour + 1)
                draft.reminderEnabled = true
            }
        case .permanent:
            draft.isRecurring = false
            if !draft.hasTime {
                draft.reminderEnabled = false
                if focusedField == .reminder {
                    focusedField = nil
                }
            }
        }
    }

    private var hasTimeBinding: Binding<Bool> {
        Binding(get: { draft.hasTime }, set: { newValue in
            guard draft.kind == .permanent else { return }
            draft.hasTime = newValue
            if !newValue {
                draft.reminderEnabled = false
                if focusedField == .reminder {
                    focusedField = nil
                }
            }
        })
    }

    private var startHourBinding: Binding<Int> {
        Binding(get: { draft.startHour }, set: { newValue in
            let clamped = min(max(newValue, 0), 23)
            draft.startHour = clamped
            if draft.endHour <= clamped {
                draft.endHour = min(24, clamped + 1)
            }
        })
    }

    private var endHourBinding: Binding<Int> {
        Binding(get: { draft.endHour }, set: { newValue in
            draft.endHour = min(max(newValue, draft.startHour + 1), 24)
        })
    }

    private var startDateBinding: Binding<Date> {
        Binding(get: { draft.date }, set: { newValue in
            let calendar = Calendar.planner
            let day = calendar.dayStart(for: newValue)
            guard !calendar.isDate(day, inSameDayAs: draft.date) else { return }
            draft.date = day
            if draft.isRecurring {
                let fallback = calendar.day(after: day, by: 30)
                if let end = draft.recurrenceEndDate {
                    if calendar.dayStart(for: end) < day {
                        draft.recurrenceEndDate = fallback
                    }
                } else {
                    draft.recurrenceEndDate = fallback
                }
            }
        })
    }

    private var recurrenceBinding: Binding<Bool> {
        Binding(get: { draft.isRecurring && draft.kind == .scheduled }, set: { newValue in
            guard draft.kind == .scheduled else {
                draft.isRecurring = false
                return
            }
            if newValue {
                draft.isRecurring = true
                if !RecurrenceInterval.isValid(draft.recurrenceIntervalDays) {
                    draft.recurrenceIntervalDays = RecurrenceInterval.daily.rawValue
                }
                let calendar = Calendar.planner
                let start = calendar.dayStart(for: draft.date)
                let fallback = calendar.day(after: start, by: 30)
                if let end = draft.recurrenceEndDate {
                    if calendar.dayStart(for: end) < start {
                        draft.recurrenceEndDate = fallback
                    }
                } else {
                    draft.recurrenceEndDate = fallback
                }
            } else {
                // Keep the interval (and end date) so re-opening the toggle
                // restores the user's previous choices. `normalized()` clears
                // the end date when the task is saved as non-recurring.
                draft.isRecurring = false
            }
        })
    }

    private var recurrenceIntervalBinding: Binding<RecurrenceInterval> {
        Binding(get: {
            RecurrenceInterval(rawValue: draft.recurrenceIntervalDays) ?? .daily
        }, set: { newValue in
            draft.recurrenceIntervalDays = newValue.rawValue
        })
    }

    private var recurrenceEndDateBinding: Binding<Date> {
        Binding(get: { recurrenceEndDateValue }, set: { newValue in
            let calendar = Calendar.planner
            let day = calendar.dayStart(for: newValue)
            draft.recurrenceEndDate = max(day, calendar.dayStart(for: draft.date))
        })
    }

    private var reminderEnabledBinding: Binding<Bool> {
        Binding(get: { draft.reminderEnabled && canRemind }, set: { newValue in
            guard canRemind else {
                draft.reminderEnabled = false
                return
            }
            draft.reminderEnabled = newValue
            if newValue {
                if reminderText.isEmpty {
                    reminderText = "5"
                    draft.reminderLeadMinutes = 5
                }
            } else if focusedField == .reminder {
                focusedField = nil
            }
        })
    }

    private var reminderTextBinding: Binding<String> {
        Binding(get: { reminderText }, set: { newValue in
            let digits = String(newValue.filter { "0123456789".contains($0) }.prefix(5))
            reminderText = digits
            if let value = Int(digits) {
                draft.reminderLeadMinutes = min(max(value, 0), 10080)
            }
        })
    }

    // MARK: - Actions

    private func cancelEditing() {
        focusedField = nil
        dismiss()
    }

    private func saveDraft() {
        focusedField = nil
        let trimmedReminder = reminderText.trimmingCharacters(in: .whitespacesAndNewlines)
        if let minutes = Int(trimmedReminder) {
            draft.reminderLeadMinutes = min(max(minutes, 0), 10080)
        } else {
            draft.reminderLeadMinutes = 5
        }

        if draft.kind == .scheduled {
            draft.hasTime = true
        } else {
            draft.isRecurring = false
            if !draft.hasTime {
                draft.reminderEnabled = false
            }
        }

        let normalized = draft.normalized()
        guard normalized.isValid, recurrenceValidationError == nil else {
            return
        }

        draft = normalized
        reminderText = String(normalized.reminderLeadMinutes)
        onSave(normalized)
    }

    private func applyCalendarSlot(startHour: Int, endHour: Int) {
        let start = min(max(startHour, 0), 23)
        let end = min(max(endHour, start + 1), 24)
        draft.startHour = start
        draft.endHour = end
        draft.hasTime = true
    }

    private func performDelete() {
        guard let onDelete = onDelete else { return }
        onDelete()
        dismiss()
    }

    private static func sanitizedDraft(_ draft: TaskDraft) -> TaskDraft {
        var copy = draft
        let calendar = Calendar.planner
        copy.date = calendar.dayStart(for: copy.date)
        if let end = copy.recurrenceEndDate {
            copy.recurrenceEndDate = calendar.dayStart(for: end)
        }
        copy.startHour = min(max(copy.startHour, 0), 23)
        copy.endHour = min(max(copy.endHour, copy.startHour + 1), 24)
        copy.priority = min(max(copy.priority, 1), 5)
        copy.reminderLeadMinutes = min(max(copy.reminderLeadMinutes, 0), 10080)
        if copy.kind == .scheduled {
            copy.hasTime = true
            if copy.isRecurring {
                if !RecurrenceInterval.isValid(copy.recurrenceIntervalDays) {
                    copy.recurrenceIntervalDays = RecurrenceInterval.daily.rawValue
                }
                if let end = copy.recurrenceEndDate, end < copy.date {
                    // An external draft (e.g. from the AI flow) may carry an
                    // end date before its start; repair it like the start-date
                    // binding does instead of leaving Save permanently blocked.
                    copy.recurrenceEndDate = calendar.day(after: copy.date, by: 30)
                }
            }
        } else {
            copy.isRecurring = false
            if !copy.hasTime {
                copy.reminderEnabled = false
            }
        }
        return copy
    }
}
