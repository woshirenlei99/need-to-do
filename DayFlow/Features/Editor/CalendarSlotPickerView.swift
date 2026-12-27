import SwiftUI
import UIKit

/// Sheet that lets the user inspect one day of system calendar events and pick
/// an hourly slot. It only reads EventKit on demand for the selected date, never
/// writes to the calendar and never caches event data to disk. Manual hour
/// selection stays available even when calendar access is denied or restricted.
///
/// Public contract:
///   `CalendarSlotPickerView(date:initialStartHour:initialEndHour:onSelect:)`
@MainActor
struct CalendarSlotPickerView: View {
    let date: Date
    let initialStartHour: Int
    let initialEndHour: Int
    let onSelect: (Int, Int) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    @State private var phase: CalendarPickerPhase = .checking
    @State private var events: [DayCalendarEvent] = []
    @State private var selectedStartHour: Int
    @State private var selectedEndHour: Int
    @State private var errorMessage: String?
    @State private var didStartLoading = false

    init(
        date: Date,
        initialStartHour: Int,
        initialEndHour: Int,
        onSelect: @escaping (Int, Int) -> Void
    ) {
        self.date = date
        self.initialStartHour = initialStartHour
        self.initialEndHour = initialEndHour
        self.onSelect = onSelect

        let safeStart = min(max(initialStartHour, 0), 23)
        let safeEnd = min(max(initialEndHour, safeStart + 1), 24)
        _selectedStartHour = State(initialValue: safeStart)
        _selectedEndHour = State(initialValue: safeEnd)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    dateHeader

                    switch phase {
                    case .checking:
                        loadingCard("正在检查日历权限…")
                    case .requesting:
                        loadingCard("正在请求日历访问权限…")
                    case .loading:
                        loadingCard("正在读取当天日程…")
                    case .accessNeeded(let state):
                        permissionCard(for: state)
                    case .ready:
                        eventsCard
                    }

                    manualCard
                }
                .padding(.horizontal, AppMetrics.pagePadding)
                .padding(.top, 12)
                .padding(.bottom, 24)
            }
            .background(Color.appBackground.ignoresSafeArea())
            .navigationTitle("从日历选择时段")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color.appBackground, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.secondaryInk)
                        .accessibilityLabel("取消选择时段")
                }
            }
            .safeAreaInset(edge: .bottom) {
                confirmBar
            }
            .task {
                await prepare()
            }
            .onChange(of: scenePhase) { _, newPhase in
                guard newPhase == .active, didStartLoading else { return }
                Task { await refreshAfterReturning() }
            }
        }
        .tint(Color.brand)
        .environment(\.locale, Locale(identifier: "zh_CN"))
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    // MARK: - Header

    private var dateHeader: some View {
        HStack(alignment: .center, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.brandSoft)
                    .frame(width: 48, height: 52)
                VStack(spacing: 0) {
                    Text("\(Calendar.planner.component(.day, from: date))")
                        .font(.system(size: 22, weight: .heavy, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Color.brand)
                    Text(PlannerFormat.weekdayShort(date))
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.brand)
                }
            }
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text("\(Calendar.planner.component(.year, from: date))年 \(PlannerFormat.monthDay(date)) \(PlannerFormat.weekdayShort(date))")
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text("查看当天日程，挑一个合适的整点时段")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.secondaryInk)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("所选日期：\(Calendar.planner.component(.year, from: date))年 \(PlannerFormat.fullDay(date))")
    }

    // MARK: - Loading / permission states

    private func loadingCard(_ text: String) -> some View {
        HStack(spacing: 12) {
            ProgressView()
                .tint(Color.brand)
            VStack(alignment: .leading, spacing: 2) {
                Text(text)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.ink)
                Text("仅读取所选日期的系统日程，不会写入或上传。")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.secondaryInk)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .paperSurface()
        .accessibilityElement(children: .combine)
    }

    private func permissionCard(for state: CalendarAccessState) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Color.warning)
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(Color.warning.opacity(0.14)))
                    .accessibilityHidden(true)
                Text(state.title)
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.ink)
                Spacer(minLength: 0)
            }

            Text(accessExplanation(for: state))
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .foregroundStyle(Color.secondaryInk)
                .fixedSize(horizontal: false, vertical: true)

            if let errorMessage = errorMessage, !errorMessage.isEmpty {
                Text(errorMessage)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.danger)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(Color.danger.opacity(0.08))
                    )
                    .accessibilityLabel("权限请求错误：\(errorMessage)")
            }

            Text("你仍可在下方手动选择整点时段，不需要日历权限。")
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(Color.ink)
                .fixedSize(horizontal: false, vertical: true)

            Button {
                openSystemSettings()
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 12, weight: .bold))
                    Text("去系统设置")
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                    Spacer(minLength: 0)
                    Image(systemName: "arrow.up.right")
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
            .accessibilityLabel("去系统设置开启日历访问")
            .accessibilityHint("打开 DayFlow 的系统设置页面")

            Text("在系统设置 → DayFlow → 日历 中开启“完整访问”。")
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .foregroundStyle(Color.tertiaryInk)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .paperSurface()
    }

    private func accessExplanation(for state: CalendarAccessState) -> String {
        switch state {
        case .denied:
            return "日历访问权限已被拒绝，因此无法显示当天的系统日程。请前往系统设置，为 DayFlow 开启“完整日历访问”；也可以直接手动选择时段。"
        case .restricted:
            return "系统限制了日历访问（可能由屏幕使用时间或设备管理策略导致）。请前往系统设置检查，或直接手动选择时段。"
        case .writeOnly:
            return "当前只允许写入日历，无法读取当天的日程。请在系统设置中改为“完整访问”，或直接手动选择时段。"
        case .notDetermined:
            return "尚未获得日历访问权限，暂时无法读取当天的日程。请前往系统设置开启，或直接手动选择时段。"
        case .unknown:
            return "暂时无法确认日历授权状态。请前往系统设置检查，或直接手动选择时段。"
        case .fullAccess:
            return "已获得日历访问权限。"
        }
    }

    private func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        _ = openURL(url)
    }

    // MARK: - Events

    private var eventsCard: some View {
        EditorCard(title: "当天日程", systemImage: "calendar") {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Color.success)
                        .accessibilityHidden(true)
                    Text("已获得日历访问权限 · 仅读取，不会写入或上传")
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(Color.secondaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Text("24 小时忙闲")
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundStyle(Color.ink)
                        Spacer(minLength: 0)
                        Text(PlannerFormat.hourRange(selectedStartHour, selectedEndHour))
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(Color.brand)
                    }
                    DayBusyBar(
                        spans: busySpans,
                        selectedStartHour: selectedStartHour,
                        selectedEndHour: selectedEndHour
                    )
                    hourTickLabels
                    HStack(spacing: 12) {
                        legendItem(color: Color.brand.opacity(0.78), stroked: false, text: "系统日程")
                        legendItem(color: Color.ink, stroked: true, text: "当前时段")
                        Spacer(minLength: 0)
                    }
                }
                .padding(10)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.surfaceRaised)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(Color.hairline, lineWidth: 1)
                )

                if events.isEmpty {
                    emptyEventsView
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("点按可用事项可套用其整点时段，再点底部“使用该时段”确认。")
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundStyle(Color.tertiaryInk)
                            .fixedSize(horizontal: false, vertical: true)
                        ForEach(events) { event in
                            eventRow(event)
                        }
                    }
                }
            }
        }
    }

    private var hourTickLabels: some View {
        HStack(spacing: 0) {
            ForEach([0, 6, 12, 18, 24], id: \.self) { hour in
                Text(PlannerFormat.hourLabel(hour))
                    .font(.system(size: 9, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Color.tertiaryInk)
                if hour != 24 {
                    Spacer(minLength: 0)
                }
            }
        }
        .accessibilityHidden(true)
    }

    private func legendItem(color: Color, stroked: Bool, text: String) -> some View {
        HStack(spacing: 4) {
            if stroked {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .stroke(color, lineWidth: 1.5)
                    .frame(width: 11, height: 9)
            } else {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(color)
                    .frame(width: 11, height: 9)
            }
            Text(text)
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .foregroundStyle(Color.secondaryInk)
        }
    }

    private var emptyEventsView: some View {
        VStack(spacing: 7) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(Color.success)
                .accessibilityHidden(true)
            Text("这一天没有系统日历事项")
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(Color.ink)
            Text("可以在下方手动挑选空闲时段。")
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(Color.secondaryInk)
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func eventRow(_ event: DayCalendarEvent) -> some View {
        if event.isSlotApplicable, let startHour = event.startHour, let endHour = event.endHour {
            let isSelected = selectedStartHour == startHour && selectedEndHour == endHour
            Button {
                selectedStartHour = startHour
                selectedEndHour = endHour
            } label: {
                HStack(alignment: .center, spacing: 10) {
                    RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                        .fill(isSelected ? Color.brand : Color.brand.opacity(0.55))
                        .frame(width: 3.5, height: 36)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(event.title)
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .foregroundStyle(Color.ink)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        HStack(spacing: 5) {
                            Text(event.timeText)
                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(Color.secondaryInk)
                            if !event.calendarName.isEmpty {
                                Text("·")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(Color.tertiaryInk)
                                Text(event.calendarName)
                                    .font(.system(size: 11, weight: .medium, design: .rounded))
                                    .foregroundStyle(Color.tertiaryInk)
                                    .lineLimit(1)
                            }
                        }
                    }
                    Spacer(minLength: 4)
                    if isSelected {
                        HStack(spacing: 4) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 13, weight: .bold))
                            Text("已套用")
                                .font(.system(size: 10, weight: .bold, design: .rounded))
                        }
                        .foregroundStyle(Color.brand)
                    } else {
                        Text(event.slotText)
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(Color.brand)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 4)
                            .background(Capsule(style: .continuous).fill(Color.brandSoft))
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 9)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(isSelected ? Color.brandSoft.opacity(0.65) : Color.surfaceRaised)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(isSelected ? Color.brand : Color.hairline, lineWidth: isSelected ? 1.6 : 1)
                )
                .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(SoftPressButtonStyle())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(event.title)，\(event.timeText)，\(event.calendarName)")
            .accessibilityValue(isSelected ? "已套用" : "点按套用 \(event.slotText)")
            .accessibilityHint("套用该事项的整点起止时间，再点底部使用该时段")
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        } else {
            nonApplicableEventRow(event)
        }
    }

    private func nonApplicableEventRow(_ event: DayCalendarEvent) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: event.isAllDay ? "sun.max.fill" : "exclamationmark.circle")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(event.isAllDay ? Color.warning : Color.tertiaryInk)
                .frame(width: 20)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(event.title)
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.ink)
                    .lineLimit(2)
                HStack(spacing: 5) {
                    Text(event.isAllDay ? "全天" : event.timeText)
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Color.secondaryInk)
                    if !event.calendarName.isEmpty {
                        Text("·")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(Color.tertiaryInk)
                        Text(event.calendarName)
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundStyle(Color.tertiaryInk)
                            .lineLimit(1)
                    }
                }
            }
            Spacer(minLength: 4)
            Text(event.isAllDay ? "全天 · 不可套用" : "不可套用")
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .foregroundStyle(Color.tertiaryInk)
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .background(Capsule(style: .continuous).fill(Color.hairline.opacity(0.45)))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.surfaceRaised.opacity(0.65))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color.hairline, lineWidth: 1)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(event.title)，\(event.isAllDay ? "全天事项，不可套用" : "\(event.timeText)，不可套用")")
    }

    private var busySpans: [HourSpan] {
        var hours = Set<Int>()
        for event in events where event.isSlotApplicable {
            guard let start = event.startHour, let end = event.endHour else { continue }
            for hour in start..<end {
                hours.insert(hour)
            }
        }

        let sorted = hours.sorted()
        var spans: [HourSpan] = []
        var spanStart: Int?
        var previous: Int?
        for hour in sorted {
            if let last = previous, hour == last + 1 {
                previous = hour
                continue
            }
            if let first = spanStart, let last = previous {
                spans.append(HourSpan(start: first, end: last + 1))
            }
            spanStart = hour
            previous = hour
        }
        if let first = spanStart, let last = previous {
            spans.append(HourSpan(start: first, end: last + 1))
        }
        return spans
    }

    // MARK: - Manual selection

    private var manualCard: some View {
        EditorCard(title: "手动选择时段", systemImage: "slider.horizontal.3") {
            VStack(alignment: .leading, spacing: 10) {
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
                        hours: Array((selectedStartHour + 1)...24),
                        accessibilityTitle: "结束时间"
                    )
                }
                Text("仅支持整点，当前时段 \(PlannerFormat.hourRange(selectedStartHour, selectedEndHour))，共 \(selectedEndHour - selectedStartHour) 小时。选好后点击底部“使用该时段”。")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var confirmBar: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                Text("当前时段")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.secondaryInk)
                Spacer(minLength: 0)
                Text(PlannerFormat.hourRange(selectedStartHour, selectedEndHour))
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Color.ink)
                Text("· \(selectedEndHour - selectedStartHour) 小时")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.tertiaryInk)
            }
            Button {
                confirmSelection()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 16, weight: .bold))
                    Text("使用该时段")
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                }
                .foregroundStyle(Color.onBrand)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .fill(Color.brand)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .stroke(Color.white.opacity(0.16), lineWidth: 1)
                )
                .contentShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
            }
            .buttonStyle(SoftPressButtonStyle())
            .accessibilityLabel("使用该时段 \(PlannerFormat.hourRange(selectedStartHour, selectedEndHour))")
            .accessibilityHint("将所选整点起止时间写回任务编辑表单")
        }
        .padding(.horizontal, AppMetrics.pagePadding)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .background(Color.appBackground.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Color.hairline)
                .frame(height: 1)
        }
    }

    // MARK: - Bindings and actions

    private var startHourBinding: Binding<Int> {
        Binding(get: { selectedStartHour }, set: { newValue in
            let clamped = min(max(newValue, 0), 23)
            selectedStartHour = clamped
            if selectedEndHour <= clamped {
                selectedEndHour = min(24, clamped + 1)
            }
        })
    }

    private var endHourBinding: Binding<Int> {
        Binding(get: { selectedEndHour }, set: { newValue in
            selectedEndHour = min(max(newValue, selectedStartHour + 1), 24)
        })
    }

    private func confirmSelection() {
        let start = min(max(selectedStartHour, 0), 23)
        let end = min(max(selectedEndHour, start + 1), 24)
        onSelect(start, end)
        dismiss()
    }

    // MARK: - Calendar loading

    @MainActor
    private func prepare() async {
        guard !didStartLoading else { return }
        didStartLoading = true
        errorMessage = nil
        phase = .checking

        let service = CalendarService()
        switch service.authorizationState {
        case .fullAccess:
            await loadEvents(using: service)
        case .notDetermined, .writeOnly, .unknown:
            await requestAccess(using: service)
        case .denied, .restricted:
            events = []
            phase = .accessNeeded(service.authorizationState)
        }
    }

    @MainActor
    private func requestAccess(using service: CalendarService) async {
        phase = .requesting
        errorMessage = nil
        let state = await service.requestFullAccess()
        errorMessage = service.lastErrorMessage
        if state == .fullAccess {
            await loadEvents(using: service)
        } else {
            events = []
            phase = .accessNeeded(state)
        }
    }

    @MainActor
    private func loadEvents(using service: CalendarService) async {
        phase = .loading
        errorMessage = nil
        let fetched = service.events(on: date)
        events = fetched
        phase = .ready
    }

    @MainActor
    private func refreshAfterReturning() async {
        guard didStartLoading else { return }
        let service = CalendarService()
        let state = service.authorizationState
        if state == .fullAccess {
            await loadEvents(using: service)
        } else {
            events = []
            phase = .accessNeeded(state)
        }
    }
}

// MARK: - File-private helpers

private enum CalendarPickerPhase: Equatable {
    case checking
    case requesting
    case loading
    case ready
    case accessNeeded(CalendarAccessState)
}

private struct HourSpan: Identifiable, Equatable {
    let start: Int
    let end: Int

    var id: String { "\(start)-\(end)" }
}

/// A compact 24-hour busy/free strip: brand fills mark hours occupied by timed
/// system events, and an outlined block shows the currently selected range.
@MainActor
private struct DayBusyBar: View {
    let spans: [HourSpan]
    let selectedStartHour: Int
    let selectedEndHour: Int

    var body: some View {
        GeometryReader { proxy in
            let width = max(proxy.size.width, 1)
            let selectionWidth = max(3, width * CGFloat(selectedEndHour - selectedStartHour) / 24.0 - 1)
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.hairline.opacity(0.5))
                    .frame(width: width, height: 20)
                ForEach(spans) { span in
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(Color.brand.opacity(0.78))
                        .frame(
                            width: max(2, width * CGFloat(span.end - span.start) / 24.0),
                            height: 14
                        )
                        .offset(x: width * CGFloat(span.start) / 24.0)
                }
                RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                    .fill(Color.ink.opacity(0.10))
                    .overlay(
                        RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                            .stroke(Color.ink, lineWidth: 1.6)
                    )
                    .frame(width: selectionWidth, height: 20)
                    .offset(x: width * CGFloat(selectedStartHour) / 24.0)
            }
            .frame(width: width, height: 24, alignment: .center)
        }
        .frame(height: 24)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityDescription)
    }

    private var accessibilityDescription: String {
        let selected = PlannerFormat.hourRange(selectedStartHour, selectedEndHour)
        let busy: String
        if spans.isEmpty {
            busy = "没有系统日程占用"
        } else {
            busy = "系统日程忙碌时段：" + spans.map { PlannerFormat.hourRange($0.start, $0.end) }.joined(separator: "、")
        }
        return "24 小时忙闲条。已选 \(selected)。\(busy)。"
    }
}
