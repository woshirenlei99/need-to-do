import Foundation
import SwiftData
import SwiftUI
import UIKit

/// End-to-end voice capture flow, presented as a sheet with no parameters:
///
/// `准备/检查 Key → 录音 → 正在转写（Groq）→ 正在解析（DeepSeek）→ 审核草稿 → 保存中 → 成功关闭`
///
/// The view owns no network or audio-session details: `AudioRecorder`,
/// `GroqClient` and `DeepSeekClient` encapsulate those. API keys are read from
/// `KeychainStore` on demand and are never logged. AI output is only written to
/// SwiftData after the user explicitly taps "确认写入 N 项任务".
@MainActor
struct VoiceCaptureView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppState.self) private var appState
    @Environment(TaskRepository.self) private var repository
    @Query private var customTags: [PlannerTag]

    @State private var recorder = AudioRecorder()
    @State private var phase: VoiceCapturePhase = .preparing
    @State private var transcript = ""
    @State private var drafts: [TaskDraft] = []
    @State private var failure: VoiceCaptureFailure?
    @State private var missingKeys: [String] = []
    @State private var editingDraft: TaskDraft?
    @State private var savedCount = 0
    @State private var showRestartConfirmation = false

    @State private var flowTask: Task<Void, Never>?
    @State private var startTask: Task<Void, Never>?
    @State private var saveTask: Task<Void, Never>?
    @State private var autoDismissTask: Task<Void, Never>?

    // MARK: - Body

    var body: some View {
        ZStack {
            Color.appBackground.ignoresSafeArea()
            VStack(spacing: 0) {
                header
                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task {
            configureRecorderCallbacks()
            prepareCredentials()
        }
        .onDisappear {
            teardown()
        }
        .sheet(item: $editingDraft) { draft in
            editorSheet(for: draft)
        }
        .confirmationDialog(
            "重新录音？",
            isPresented: $showRestartConfirmation,
            titleVisibility: .visible
        ) {
            Button("重新录音", role: .destructive) {
                restartRecording()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("当前识别出的任务草稿将被丢弃，不会写入日程。")
        }
        .interactiveDismissDisabled(phase.blocksInteractiveDismiss)
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.brandSoft)
                Image(systemName: "waveform")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Color.brand)
            }
            .frame(width: 38, height: 38)

            VStack(alignment: .leading, spacing: 2) {
                Text("语音录入")
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.ink)
                Text(headerSubtitle)
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.secondaryInk)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Button(action: { closeSheet() }) {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Color.secondaryInk)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(Color.surface))
                    .overlay(Circle().stroke(Color.hairline, lineWidth: 1))
            }
            .buttonStyle(SoftPressButtonStyle())
            .disabled(phase == .saving || phase == .saved)
            .opacity(phase == .saving || phase == .saved ? 0.4 : 1)
            .accessibilityLabel("关闭语音录入")
        }
        .padding(.horizontal, 20)
        .padding(.top, 14)
        .padding(.bottom, 10)
    }

    private var headerSubtitle: String {
        switch phase {
        case .preparing: return "正在检查配置"
        case .missingKeys: return "需要先配置 API Key"
        case .idle: return "说一段话，自动整理成任务"
        case .requestingPermission: return "正在请求麦克风权限"
        case .recording: return "正在聆听，说完点停止"
        case .transcribing: return "正在转写语音"
        case .parsing: return "正在整理任务"
        case .reviewing: return "请核对任务草稿"
        case .saving: return "正在写入任务"
        case .saved: return "写入完成"
        case .failed: return "未完成，请重试"
        }
    }

    // MARK: - Phase content

    @ViewBuilder
    private var content: some View {
        switch phase {
        case .preparing:
            VoiceLoadingContent(
                title: "正在检查配置…",
                message: "正在确认 API Key 是否就绪"
            )
        case .missingKeys:
            keyMissingView
        case .idle:
            idleView
        case .requestingPermission:
            VoiceLoadingContent(
                title: "正在准备麦克风…",
                message: "首次使用时会请求麦克风权限，请选择“允许”"
            )
        case .recording:
            recordingView
        case .transcribing:
            processingView(isParsing: false)
        case .parsing:
            processingView(isParsing: true)
        case .reviewing, .saving:
            reviewView
        case .saved:
            savedView
        case .failed(let failure):
            failureView(failure)
        }
    }

    // MARK: - Computed helpers

    private var tagDefinitions: [TagDefinition] {
        TagCatalog.all(custom: customTags.filter { $0.modelContext != nil && !$0.isDeleted })
    }

    /// Drafts that will actually be written: normalized and with a non-empty title.
    private var readyDrafts: [TaskDraft] {
        drafts.map { $0.normalized() }.filter { $0.isValid }
    }

    private var confirmButtonTitle: String {
        "确认写入 \(readyDrafts.count) 项任务"
    }

    private var bottomHint: String {
        if phase == .saving { return "正在写入，请稍候…" }
        let invalidCount = drafts.count - readyDrafts.count
        if invalidCount > 0 {
            return "有 \(invalidCount) 项缺少标题，不会写入；请编辑补全或删除。"
        }
        return "写入后可在日视图中查看、编辑或删除。"
    }

    // MARK: - Idle

    private var idleView: some View {
        ScrollView {
            VoiceIdleContent(onStart: { beginRecording() })
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 28)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
        }
    }

    // MARK: - Recording

    private var recordingView: some View {
        ScrollView {
            VoiceRecordingContent(
                elapsed: recorder.elapsed,
                maxDuration: recorder.maxDuration,
                meterLevel: recorder.meterLevel,
                onStop: { stopRecordingAndTranscribe() },
                onCancel: { cancelRecording() }
            )
            .padding(.horizontal, 20)
            .padding(.top, 10)
            .padding(.bottom, 28)
        }
    }

    // MARK: - Transcribing / parsing

    private func processingView(isParsing: Bool) -> some View {
        ScrollView {
            VStack(spacing: 16) {
                VStack(spacing: 14) {
                    ZStack {
                        Circle()
                            .fill(Color.brandSoft)
                            .frame(width: 84, height: 84)
                        Image(systemName: isParsing ? "sparkles" : "waveform")
                            .font(.system(size: 30, weight: .semibold))
                            .foregroundStyle(Color.brand)
                    }
                    ProgressView()
                        .tint(Color.brand)
                    Text(isParsing ? "正在理解你的安排…" : "正在转写语音…")
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.ink)
                        .multilineTextAlignment(.center)
                    Text(isParsing ? "DeepSeek 正在把口述整理成可编辑的任务草稿" : "Groq Whisper 正在把录音变成文字")
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .foregroundStyle(Color.secondaryInk)
                        .multilineTextAlignment(.center)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 26)
                .padding(.horizontal, 18)
                .paperSurface(cornerRadius: 22)

                HStack(spacing: 8) {
                    processingStep(number: 1, title: "转写", isActive: !isParsing, isDone: isParsing)
                    Rectangle()
                        .fill(Color.hairline)
                        .frame(width: 22, height: 1)
                    processingStep(number: 2, title: "整理", isActive: isParsing, isDone: false)
                }

                if isParsing, !transcript.isEmpty {
                    VoiceTranscriptCard(text: transcript)
                }

                Button(action: { cancelCurrentFlow() }) {
                    Text("取消并返回")
                        .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.secondaryInk)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 9)
                        .background(Capsule().fill(Color.surface))
                        .overlay(Capsule().stroke(Color.hairline, lineWidth: 1))
                }
                .buttonStyle(SoftPressButtonStyle())
                .accessibilityLabel("取消当前转写或解析并返回")
                .padding(.top, 2)
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 26)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
    }

    private func processingStep(number: Int, title: String, isActive: Bool, isDone: Bool) -> some View {
        HStack(spacing: 6) {
            ZStack {
                Circle()
                    .fill(isActive ? Color.brand : (isDone ? Color.success : Color.hairline.opacity(0.6)))
                    .frame(width: 20, height: 20)
                if isDone {
                    Image(systemName: "checkmark")
                        .font(.system(size: 9, weight: .heavy))
                        .foregroundStyle(Color.white)
                } else {
                    Text("\(number)")
                        .font(.system(size: 10, weight: .heavy, design: .rounded))
                        .foregroundStyle(isActive ? Color.white : Color.secondaryInk)
                }
            }
            Text(title)
                .font(.system(size: 12, weight: isActive ? .bold : .semibold, design: .rounded))
                .foregroundStyle(isActive ? Color.brand : Color.secondaryInk)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Capsule().fill(isActive ? Color.brandSoft : Color.surface))
        .overlay(Capsule().stroke(isActive ? Color.brand.opacity(0.30) : Color.hairline, lineWidth: 1))
    }

    // MARK: - Review

    private var reviewView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VoiceTranscriptCard(text: transcript)

                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("识别出的任务")
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.ink)
                    Text("\(drafts.count) 项")
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.brand)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color.brandSoft))
                    Spacer(minLength: 4)
                    Text("请核对，可点编辑修改")
                        .font(.system(size: 11.5, weight: .medium, design: .rounded))
                        .foregroundStyle(Color.tertiaryInk)
                }
                .padding(.top, 2)

                if drafts.isEmpty {
                    emptyResultCard
                } else {
                    ForEach(drafts) { draft in
                        VoiceReviewTaskCard(
                            draft: draft,
                            definitions: tagDefinitions,
                            isDisabled: phase == .saving,
                            onEdit: { editingDraft = draft },
                            onDelete: { deleteDraft(draft.id) }
                        )
                    }
                    reviewSecondaryActions
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 6)
            .padding(.bottom, 22)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !drafts.isEmpty {
                reviewBottomBar
            }
        }
    }

    private var emptyResultCard: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(Color.brandSoft)
                    .frame(width: 58, height: 58)
                Image(systemName: "text.quote")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(Color.brand)
            }
            Text("没有可写入的任务")
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .foregroundStyle(Color.ink)
                .multilineTextAlignment(.center)
            Text("没有从这段话里识别出明确的安排，或者草稿已经被你移除。可以重新解析这段文字，或补充时间与要做的事再录一次。")
                .font(.system(size: 12.5, weight: .medium, design: .rounded))
                .foregroundStyle(Color.secondaryInk)
                .multilineTextAlignment(.center)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 10) {
                Button(action: { restartRecording() }) {
                    VoicePrimaryActionLabel(title: "重新录音", icon: "mic.fill")
                }
                .buttonStyle(SoftPressButtonStyle())

                Button(action: { retryParsing() }) {
                    VoiceSecondaryActionLabel(title: "重新解析这段文字", icon: "arrow.clockwise")
                }
                .buttonStyle(SoftPressButtonStyle())
            }
            .padding(.top, 4)
        }
        .padding(18)
        .frame(maxWidth: .infinity)
        .paperSurface(cornerRadius: 22)
    }

    private var reviewSecondaryActions: some View {
        Button(action: { requestRestartRecording() }) {
            VoiceSecondaryActionLabel(title: "重新录音", icon: "mic.fill")
        }
        .buttonStyle(SoftPressButtonStyle())
        .disabled(phase == .saving)
        .opacity(phase == .saving ? 0.45 : 1)
    }

    private var reviewBottomBar: some View {
        VStack(spacing: 7) {
            Button(action: { saveDrafts() }) {
                VoicePrimaryActionLabel(
                    title: confirmButtonTitle,
                    icon: "checkmark.circle.fill",
                    isLoading: phase == .saving
                )
            }
            .buttonStyle(SoftPressButtonStyle())
            .disabled(readyDrafts.isEmpty || phase == .saving)
            .opacity(readyDrafts.isEmpty ? 0.45 : 1)
            .accessibilityLabel(confirmButtonTitle)

            Text(bottomHint)
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(readyDrafts.isEmpty ? Color.danger : Color.tertiaryInk)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 20)
        .padding(.top, 10)
        .padding(.bottom, 6)
        .background(
            Color.appBackground
                .overlay(alignment: .top) {
                    Rectangle()
                        .fill(Color.hairline)
                        .frame(height: 1)
                }
                .ignoresSafeArea(edges: .bottom)
        )
    }

    // MARK: - Saved

    private var savedView: some View {
        VStack(spacing: 16) {
            ZStack {
                Circle()
                    .fill(Color.success.opacity(0.14))
                    .frame(width: 96, height: 96)
                Image(systemName: "checkmark")
                    .font(.system(size: 38, weight: .bold))
                    .foregroundStyle(Color.success)
            }
            Text(savedCount == 1 ? "已写入 1 项任务" : "已写入 \(savedCount) 项任务")
                .font(.system(size: 22, weight: .bold, design: .rounded))
                .foregroundStyle(Color.ink)
                .multilineTextAlignment(.center)
            Text("正在返回日程…")
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .foregroundStyle(Color.secondaryInk)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(32)
    }

    // MARK: - Missing keys

    private var keyMissingView: some View {
        ScrollView {
            VStack(spacing: 14) {
                VStack(spacing: 14) {
                    ZStack {
                        Circle()
                            .fill(Color.brandSoft)
                            .frame(width: 78, height: 78)
                        Image(systemName: "key.fill")
                            .font(.system(size: 28, weight: .semibold))
                            .foregroundStyle(Color.brand)
                    }
                    Text("还差一步：配置 API Key")
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.ink)
                        .multilineTextAlignment(.center)
                    Text("语音录入需要两把钥匙：Groq 负责把语音转成文字，DeepSeek 负责把文字整理成任务。")
                        .font(.system(size: 13.5, weight: .medium, design: .rounded))
                        .foregroundStyle(Color.secondaryInk)
                        .multilineTextAlignment(.center)
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
                .padding(.horizontal, 18)
                .paperSurface(cornerRadius: 22)

                VStack(alignment: .leading, spacing: 10) {
                    Text("尚未配置")
                        .font(.system(size: 12.5, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.secondaryInk)
                    ForEach(missingKeys, id: \.self) { key in
                        HStack(spacing: 9) {
                            Image(systemName: "exclamationmark.circle.fill")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(Color.warning)
                            Text(key)
                                .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                                .foregroundStyle(Color.ink)
                                .multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                        }
                    }
                    Divider()
                        .overlay(Color.hairline)
                    VStack(alignment: .leading, spacing: 8) {
                        VoiceStepRow(number: "1", text: "点下方“前往设置”，在 AI 语音录入区域粘贴你的 Key")
                        VoiceStepRow(number: "2", text: "保存后回到日视图，再打开语音录入")
                    }
                    Text("Key 只保存在本机系统钥匙串，不会写入其他文件或日志。")
                        .font(.system(size: 11.5, weight: .medium, design: .rounded))
                        .foregroundStyle(Color.tertiaryInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .paperSurface(cornerRadius: 20)

                VStack(spacing: 10) {
                    Button(action: { goToSettings() }) {
                        VoicePrimaryActionLabel(title: "前往设置", icon: "gearshape.fill")
                    }
                    .buttonStyle(SoftPressButtonStyle())

                    Button(action: { closeSheet() }) {
                        VoiceSecondaryActionLabel(title: "稍后再说", icon: "xmark")
                    }
                    .buttonStyle(SoftPressButtonStyle())
                }
                .padding(.top, 2)
            }
            .padding(.horizontal, 20)
            .padding(.top, 6)
            .padding(.bottom, 26)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: - Failure

    private func failureView(_ failure: VoiceCaptureFailure) -> some View {
        ScrollView {
            VStack(spacing: 14) {
                VStack(spacing: 14) {
                    ZStack {
                        Circle()
                            .fill(failure.stage == .permission ? Color.warning.opacity(0.16) : Color.danger.opacity(0.12))
                            .frame(width: 76, height: 76)
                        Image(systemName: failure.symbolName)
                            .font(.system(size: 28, weight: .semibold))
                            .foregroundStyle(failure.stage == .permission ? Color.warning : Color.danger)
                    }
                    Text(failure.title)
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.ink)
                        .multilineTextAlignment(.center)
                    Text(failure.message)
                        .font(.system(size: 13.5, weight: .medium, design: .rounded))
                        .foregroundStyle(Color.secondaryInk)
                        .multilineTextAlignment(.center)
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
                .padding(.horizontal, 18)
                .paperSurface(cornerRadius: 22)

                if !transcript.isEmpty {
                    VoiceTranscriptCard(text: transcript)
                }

                VStack(spacing: 10) {
                    Button(action: { primaryFailureAction(for: failure.stage) }) {
                        VoicePrimaryActionLabel(
                            title: primaryFailureTitle(for: failure.stage),
                            icon: primaryFailureIcon(for: failure.stage)
                        )
                    }
                    .buttonStyle(SoftPressButtonStyle())

                    secondaryFailureButton(for: failure.stage)
                }
                .padding(.top, 2)
            }
            .padding(.horizontal, 20)
            .padding(.top, 6)
            .padding(.bottom, 26)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
    }

    private func primaryFailureAction(for stage: VoiceCaptureFailure.Stage) {
        switch stage {
        case .permission, .recording:
            beginRecording()
        case .transcription:
            retryTranscription()
        case .parsing:
            retryParsing()
        }
    }

    private func primaryFailureTitle(for stage: VoiceCaptureFailure.Stage) -> String {
        switch stage {
        case .permission: return "重新尝试"
        case .recording: return "再试一次"
        case .transcription: return "重试转写"
        case .parsing: return "重试解析"
        }
    }

    private func primaryFailureIcon(for stage: VoiceCaptureFailure.Stage) -> String {
        switch stage {
        case .permission, .transcription, .parsing: return "arrow.clockwise"
        case .recording: return "mic.fill"
        }
    }

    @ViewBuilder
    private func secondaryFailureButton(for stage: VoiceCaptureFailure.Stage) -> some View {
        switch stage {
        case .permission:
            Button(action: { openSystemSettings() }) {
                VoiceSecondaryActionLabel(title: "打开系统设置", icon: "gearshape")
            }
            .buttonStyle(SoftPressButtonStyle())
        case .recording:
            Button(action: { closeSheet() }) {
                VoiceSecondaryActionLabel(title: "关闭", icon: "xmark")
            }
            .buttonStyle(SoftPressButtonStyle())
        case .transcription, .parsing:
            Button(action: { requestRestartRecording() }) {
                VoiceSecondaryActionLabel(title: "重新录音", icon: "mic.fill")
            }
            .buttonStyle(SoftPressButtonStyle())
        }
    }

    // MARK: - Credentials

    private func prepareCredentials() {
        let missing = missingKeyLabels()
        missingKeys = missing
        switch phase {
        case .preparing, .missingKeys:
            phase = missing.isEmpty ? .idle : .missingKeys
        default:
            break
        }
    }

    private func missingKeyLabels() -> [String] {
        var labels: [String] = []
        if configuredKey(for: KeychainAccount.groq) == nil {
            labels.append("Groq API Key（语音转写）")
        }
        if configuredKey(for: KeychainAccount.deepSeek) == nil {
            labels.append("DeepSeek API Key（任务解析）")
        }
        return labels
    }

    private func configuredKey(for account: String) -> String? {
        guard let raw = KeychainStore.shared.read(account: account) else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private func presentMissingConfiguration(_ labels: [String]) {
        missingKeys = labels
        phase = .missingKeys
    }

    // MARK: - Lifecycle / navigation

    private func configureRecorderCallbacks() {
        recorder.onAutoStop = {
            self.handleAutoStop()
        }
        recorder.onRecordingFailed = { message in
            self.handleRecordingInterruption(message)
        }
    }

    private func goToSettings() {
        guard phase == .missingKeys else { return }
        teardown()
        dismiss()
        // Switch tabs only after the sheet has started dismissing, so the
        // presentation remains valid while it closes.
        let state = appState
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(420))
            state.selectedTab = .settings
        }
    }

    private func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    private func closeSheet() {
        guard phase != .saving, phase != .saved else { return }
        teardown()
        dismiss()
    }

    /// Cancels every in-flight task and removes the audio temp file. Called on
    /// explicit close and on `.onDisappear`; idempotent. Does not clear
    /// `drafts`/`transcript` because `.onDisappear` also fires when a child
    /// sheet (the editor) is presented on some OS versions.
    private func teardown() {
        flowTask?.cancel()
        flowTask = nil
        startTask?.cancel()
        startTask = nil
        saveTask?.cancel()
        saveTask = nil
        autoDismissTask?.cancel()
        autoDismissTask = nil
        recorder.onAutoStop = nil
        recorder.onRecordingFailed = nil
        recorder.cancel()
    }

    // MARK: - Recording flow

    private func beginRecording() {
        guard phase != .saving, phase != .saved else { return }
        let missing = missingKeyLabels()
        if !missing.isEmpty {
            missingKeys = missing
            phase = .missingKeys
            return
        }

        flowTask?.cancel()
        flowTask = nil
        saveTask?.cancel()
        saveTask = nil
        autoDismissTask?.cancel()
        autoDismissTask = nil
        configureRecorderCallbacks()

        failure = nil
        transcript = ""
        drafts = []
        editingDraft = nil
        savedCount = 0
        showRestartConfirmation = false
        phase = .requestingPermission

        startTask?.cancel()
        startTask = Task { @MainActor in
            do {
                try await self.recorder.start()
                guard !Task.isCancelled else {
                    self.recorder.cancel()
                    return
                }
                self.phase = .recording
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                let newFailure = Self.recordingFailure(from: error)
                self.failure = newFailure
                self.phase = .failed(newFailure)
            }
        }
    }

    private func cancelRecording() {
        guard phase == .recording || phase == .requestingPermission else { return }
        startTask?.cancel()
        startTask = nil
        recorder.cancel()
        transcript = ""
        drafts = []
        failure = nil
        phase = .idle
    }

    private func stopRecordingAndTranscribe() {
        guard phase == .recording else { return }
        guard let url = recorder.stop(), FileManager.default.fileExists(atPath: url.path) else {
            recorder.cancel()
            let newFailure = VoiceCaptureFailure(
                stage: .recording,
                title: "录音没有保存成功",
                message: "没有找到刚录好的音频。请检查存储空间后重新录音。"
            )
            failure = newFailure
            phase = .failed(newFailure)
            return
        }
        startTranscriptionFlow(audioURL: url)
    }

    /// Called by `AudioRecorder` when the 180 s cap (or a system finish) stops
    /// the recording. The recording is already stopped at this point.
    private func handleAutoStop() {
        guard phase == .recording else { return }
        guard let url = recorder.currentRecordingURL, FileManager.default.fileExists(atPath: url.path) else {
            recorder.cancel()
            let newFailure = VoiceCaptureFailure(
                stage: .recording,
                title: "录音没有保存成功",
                message: "没有找到刚录好的音频。请检查存储空间后重新录音。"
            )
            failure = newFailure
            phase = .failed(newFailure)
            return
        }
        startTranscriptionFlow(audioURL: url)
    }

    private func handleRecordingInterruption(_ message: String) {
        guard phase == .recording else { return }
        recorder.cancel()
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        let newFailure = VoiceCaptureFailure(
            stage: .recording,
            title: "录音中断了",
            message: trimmed.isEmpty ? "录音被系统中断了，请检查麦克风后重新录音。" : trimmed
        )
        failure = newFailure
        phase = .failed(newFailure)
    }

    private func cancelCurrentFlow() {
        flowTask?.cancel()
        flowTask = nil
        startTask?.cancel()
        startTask = nil
        recorder.cancel()
        transcript = ""
        drafts = []
        failure = nil
        editingDraft = nil
        phase = .idle
    }

    // MARK: - Transcription + parsing

    private func startTranscriptionFlow(audioURL: URL) {
        flowTask?.cancel()
        failure = nil
        phase = .transcribing
        flowTask = Task { @MainActor in
            let missing = self.missingKeyLabels()
            guard missing.isEmpty else {
                self.presentMissingConfiguration(missing)
                return
            }
            guard let key = self.configuredKey(for: KeychainAccount.groq) else {
                self.presentMissingConfiguration(self.missingKeyLabels())
                return
            }
            do {
                let text = try await GroqClient.transcribe(audioFileURL: audioURL, apiKey: key)
                guard !Task.isCancelled else { return }
                self.transcript = text
                // The audio is no longer needed once a transcript exists. Any
                // transcription retry would come from a fresh recording.
                self.recorder.discardRecordingFile()
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                let newFailure = VoiceCaptureFailure(
                    stage: .transcription,
                    title: "转写失败",
                    message: Self.readableMessage(for: error, fallback: "语音转写没有成功，请检查网络后重试。")
                )
                self.failure = newFailure
                self.phase = .failed(newFailure)
                return
            }
            await self.continueToParsing()
        }
    }

    /// Uses the stored transcript to call DeepSeek and move to the review phase.
    /// Runs in the caller's task so cancelling `flowTask` cancels the request.
    @MainActor
    private func continueToParsing() async {
        let missing = missingKeyLabels()
        guard missing.isEmpty else {
            presentMissingConfiguration(missing)
            return
        }
        guard let key = configuredKey(for: KeychainAccount.deepSeek) else {
            presentMissingConfiguration(missingKeyLabels())
            return
        }
        phase = .parsing
        do {
            let parsed = try await DeepSeekClient.parseTasks(
                transcript: transcript,
                referenceDate: appState.selectedDate,
                tagDefinitions: tagDefinitions,
                defaultReminderLeadMinutes: SettingsKeys.defaultReminderValue(),
                apiKey: key
            )
            guard !Task.isCancelled else { return }
            drafts = parsed
            editingDraft = nil
            phase = .reviewing
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            let newFailure = VoiceCaptureFailure(
                stage: .parsing,
                title: "解析失败",
                message: Self.readableMessage(for: error, fallback: "AI 没能把这段口述整理成任务，请重试或重新录音。")
            )
            failure = newFailure
            phase = .failed(newFailure)
        }
    }

    private func retryTranscription() {
        if let url = recorder.stop() {
            startTranscriptionFlow(audioURL: url)
        } else {
            restartRecording()
        }
    }

    private func retryParsing() {
        let text = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            restartRecording()
            return
        }
        flowTask?.cancel()
        failure = nil
        phase = .parsing
        flowTask = Task { @MainActor in
            await self.continueToParsing()
        }
    }

    private func restartRecording() {
        guard phase != .saving, phase != .saved else { return }
        flowTask?.cancel()
        flowTask = nil
        saveTask?.cancel()
        saveTask = nil
        recorder.cancel()
        beginRecording()
    }

    private func requestRestartRecording() {
        guard phase != .saving, phase != .saved else { return }
        if drafts.isEmpty {
            restartRecording()
        } else {
            showRestartConfirmation = true
        }
    }

    // MARK: - Review edits

    private func deleteDraft(_ id: UUID) {
        guard phase == .reviewing else { return }
        withAnimation(.snappy(duration: 0.22)) {
            drafts.removeAll { $0.id == id }
        }
    }

    private func editorSheet(for draft: TaskDraft) -> some View {
        // AI drafts are not persisted yet, so the editor is the same "new task"
        // form: the user may correct an AI misclassification of kind here.
        TaskEditorView(
            draft: draft,
            isKindLocked: false,
            onSave: { updated in
                applyEditorSave(originalID: draft.id, updated: updated)
            },
            onDelete: nil
        )
    }

    private func applyEditorSave(originalID: UUID, updated: TaskDraft) {
        guard let index = drafts.firstIndex(where: { $0.id == originalID }) else { return }
        var normalized = updated.normalized()
        // Keep the row identity stable even if the editor ever regenerated an id.
        normalized.id = originalID
        withAnimation(.snappy(duration: 0.22)) {
            drafts[index] = normalized
        }
        editingDraft = nil
    }

    // MARK: - Saving

    private func saveDrafts() {
        guard phase == .reviewing else { return }
        let ready = readyDrafts
        guard !ready.isEmpty else { return }
        failure = nil
        phase = .saving

        saveTask?.cancel()
        saveTask = Task { @MainActor in
            // Let the "saving" UI render before the synchronous SwiftData writes.
            try? await Task.sleep(for: .milliseconds(160))
            guard !Task.isCancelled else { return }

            var saved = 0
            for draft in ready {
                if self.repository.createTask(from: draft.normalized()) != nil {
                    saved += 1
                }
            }
            guard !Task.isCancelled else { return }
            guard saved > 0 else {
                self.phase = .reviewing
                self.appState.showToast("写入没有成功，请再试一次")
                return
            }

            self.savedCount = saved
            self.appState.showToast(saved == 1 ? "已写入 1 项任务" : "已写入 \(saved) 项任务")
            self.phase = .saved

            self.autoDismissTask?.cancel()
            self.autoDismissTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(700))
                guard !Task.isCancelled else { return }
                self.dismiss()
            }
        }
    }

    // MARK: - Static helpers

    private static func recordingFailure(from error: Error) -> VoiceCaptureFailure {
        if let recorderError = error as? AudioRecorderError {
            switch recorderError {
            case .permissionDenied:
                return VoiceCaptureFailure(
                    stage: .permission,
                    title: "需要麦克风权限",
                    message: recorderError.errorDescription ?? "未获得麦克风权限。请前往系统设置开启后重试。"
                )
            default:
                return VoiceCaptureFailure(
                    stage: .recording,
                    title: "无法开始录音",
                    message: recorderError.errorDescription ?? "录音启动失败，请稍后重试。"
                )
            }
        }
        return VoiceCaptureFailure(
            stage: .recording,
            title: "无法开始录音",
            message: "录音启动失败，请稍后重试。"
        )
    }

    private static func readableMessage(for error: Error, fallback: String) -> String {
        if let localized = error as? LocalizedError,
           let message = localized.errorDescription,
           !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return message
        }
        return fallback
    }
}
