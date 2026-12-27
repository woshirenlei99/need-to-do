import Foundation
import SwiftUI

// MARK: - Shared button labels

/// Filled brand button used for the main action on every screen of the flow.
@MainActor
struct VoicePrimaryActionLabel: View {
    let title: String
    let icon: String
    var isLoading: Bool = false

    var body: some View {
        HStack(spacing: 8) {
            if isLoading {
                ProgressView()
                    .tint(Color.white)
                    .scaleEffect(0.85)
            } else {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .bold))
            }
            Text(title)
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.82)
        }
        .foregroundStyle(Color.white)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 15)
        .padding(.horizontal, 14)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.brand)
                .shadow(color: Color.brand.opacity(0.24), radius: 12, x: 0, y: 6)
        )
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

/// Paper-coloured secondary button used for "重新录音", "取消" and similar.
@MainActor
struct VoiceSecondaryActionLabel: View {
    let title: String
    let icon: String

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .bold))
            Text(title)
                .font(.system(size: 14.5, weight: .bold, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.82)
        }
        .foregroundStyle(Color.ink)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12.5)
        .padding(.horizontal, 14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.hairline, lineWidth: 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// Numbered instruction row used on the "missing API keys" screen.
@MainActor
struct VoiceStepRow: View {
    let number: String
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 9) {
            Text(number)
                .font(.system(size: 10.5, weight: .heavy, design: .rounded))
                .foregroundStyle(Color.brand)
                .frame(width: 20, height: 20)
                .background(Circle().fill(Color.brandSoft))
            Text(text)
                .font(.system(size: 12.5, weight: .medium, design: .rounded))
                .foregroundStyle(Color.secondaryInk)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
    }
}

// MARK: - Loading

/// Centered spinner used while checking credentials or requesting permission.
@MainActor
struct VoiceLoadingContent: View {
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: 14) {
            ProgressView()
                .controlSize(.large)
                .tint(Color.brand)
            Text(title)
                .font(.system(size: 18, weight: .bold, design: .rounded))
                .foregroundStyle(Color.ink)
                .multilineTextAlignment(.center)
            Text(message)
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .foregroundStyle(Color.secondaryInk)
                .multilineTextAlignment(.center)
                .lineSpacing(2)
        }
        .frame(maxWidth: 360)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(32)
    }
}

// MARK: - Recording visuals

/// Living waveform driven by `AudioRecorder.meterLevel` and a lightweight
/// timeline so the bars keep breathing even in near-silence.
@MainActor
struct VoiceWaveformView: View {
    let level: Double
    let isActive: Bool

    private let barCount = 25

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 24.0, paused: !isActive)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: 4) {
                ForEach(0..<barCount, id: \.self) { index in
                    let wave = 0.5 + 0.5 * sin(time * 5.6 + Double(index) * 0.58)
                    let pulse = 0.32 + 0.68 * wave
                    let amplitude = max(0.06, min(1.0, level)) * pulse
                    Capsule(style: .continuous)
                        .fill(Color.danger.opacity(0.40 + 0.52 * amplitude))
                        .frame(width: 4, height: 8 + CGFloat(amplitude) * 54)
                }
            }
            .frame(height: 68)
        }
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true)
    }
}

/// Large red microphone with soft pulsing rings. The rings are decorative; the
/// timer and waveform carry the real recording feedback.
@MainActor
struct VoicePulseView: View {
    let level: Double
    @State private var isPulsing = false

    var body: some View {
        ZStack {
            ForEach(0..<2, id: \.self) { index in
                Circle()
                    .stroke(Color.danger.opacity(0.24), lineWidth: 2)
                    .frame(width: 112, height: 112)
                    .scaleEffect(isPulsing ? 1.38 + CGFloat(index) * 0.20 : 0.92)
                    .opacity(isPulsing ? 0 : 0.65)
                    .animation(
                        .easeOut(duration: 1.9)
                            .repeatForever(autoreverses: false)
                            .delay(Double(index) * 0.7),
                        value: isPulsing
                    )
            }
            Circle()
                .fill(
                    LinearGradient(
                        colors: [Color.danger, Color(hex: "9F3036")],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: 94, height: 94)
                .scaleEffect(1.0 + CGFloat(min(max(level, 0), 1)) * 0.06)
                .shadow(color: Color.danger.opacity(0.34), radius: 16, x: 0, y: 8)
            Image(systemName: "mic.fill")
                .font(.system(size: 34, weight: .semibold))
                .foregroundStyle(Color.white)
        }
        .frame(width: 192, height: 192)
        .onAppear { isPulsing = true }
        .accessibilityHidden(true)
    }
}

// MARK: - Idle

/// Pre-recording hero: explanation, big record button, example phrases and a
/// short privacy note.
@MainActor
struct VoiceIdleContent: View {
    let onStart: () -> Void

    private let examples = [
        "明天上午 10 点开项目周会，提前 10 分钟提醒我",
        "每天下午 6 点健身，标签选运动",
        "每周一上午 9 点交周报，很重要"
    ]

    var body: some View {
        VStack(spacing: 20) {
            VStack(spacing: 12) {
                HStack(spacing: 5) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 11, weight: .bold))
                    Text("AI 语音录入")
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                }
                .foregroundStyle(Color.brand)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Capsule().fill(Color.brandSoft))

                Text("说一段话，\n自动变成任务草稿")
                    .font(.system(size: 27, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.ink)
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)

                Text("时间、优先级、重复和标签，听懂了就替你填好。\n写入之前，每一项都由你确认。")
                    .font(.system(size: 13.5, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.secondaryInk)
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 8)

            VStack(spacing: 12) {
                Button(action: onStart) {
                    ZStack {
                        Circle()
                            .fill(Color.brand.opacity(0.10))
                            .frame(width: 132, height: 132)
                        Circle()
                            .fill(Color.brand.opacity(0.16))
                            .frame(width: 112, height: 112)
                        Circle()
                            .fill(Color.brand)
                            .frame(width: 88, height: 88)
                            .shadow(color: Color.brand.opacity(0.30), radius: 14, x: 0, y: 7)
                        Image(systemName: "mic.fill")
                            .font(.system(size: 34, weight: .semibold))
                            .foregroundStyle(Color.white)
                    }
                    .frame(width: 140, height: 140)
                }
                .buttonStyle(SoftPressButtonStyle())
                .accessibilityLabel("开始录音")
                .accessibilityHint("点按后开始录音，说完再点停止")

                Text("点击开始说话")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.ink)

                Text("最长 3 分钟，到时会自动停止并开始转写")
                    .font(.system(size: 11.5, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.tertiaryInk)
                    .multilineTextAlignment(.center)
            }

            exampleCard
            privacyNote
        }
    }

    private var exampleCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "text.quote")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Color.brand)
                Text("试试这样说")
                    .font(.system(size: 12.5, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.secondaryInk)
            }
            ForEach(examples, id: \.self) { example in
                HStack(alignment: .top, spacing: 8) {
                    Circle()
                        .fill(Color.brand.opacity(0.55))
                        .frame(width: 5, height: 5)
                        .padding(.top, 6)
                    Text(example)
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .foregroundStyle(Color.ink)
                        .multilineTextAlignment(.leading)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .paperSurface(cornerRadius: 20)
    }

    private var privacyNote: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "lock.shield.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.success)
            Text("录音仅用于本次转写，转写完成后立即删除本机临时文件；API Key 保存在系统钥匙串，不会写入其他位置或日志。")
                .font(.system(size: 11.5, weight: .medium, design: .rounded))
                .foregroundStyle(Color.tertiaryInk)
                .multilineTextAlignment(.leading)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 6)
    }
}

// MARK: - Recording

/// Active recording screen: pulse, timer, waveform, progress, stop and cancel.
@MainActor
struct VoiceRecordingContent: View {
    let elapsed: TimeInterval
    let maxDuration: TimeInterval
    let meterLevel: Double
    let onStop: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            VoicePulseView(level: meterLevel)

            VStack(spacing: 5) {
                Text("正在聆听")
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.ink)
                Text("放轻松，像平时说话一样就好")
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.secondaryInk)
            }

            timerCard

            Button(action: onStop) {
                VStack(spacing: 9) {
                    ZStack {
                        Circle()
                            .fill(Color.danger)
                            .frame(width: 78, height: 78)
                            .shadow(color: Color.danger.opacity(0.30), radius: 14, x: 0, y: 6)
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(Color.white)
                            .frame(width: 25, height: 25)
                    }
                    Text("说完了，停止")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.ink)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(SoftPressButtonStyle())
            .accessibilityLabel("停止录音并开始转写")

            Button(action: onCancel) {
                Text("取消录音")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.secondaryInk)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 9)
                    .background(Capsule().fill(Color.surface))
                    .overlay(Capsule().stroke(Color.hairline, lineWidth: 1))
            }
            .buttonStyle(SoftPressButtonStyle())
            .accessibilityLabel("取消录音并删除临时文件")

            Text("录音只用于本次转写，转写完成后立即删除本机临时文件。")
                .font(.system(size: 11.5, weight: .medium, design: .rounded))
                .foregroundStyle(Color.tertiaryInk)
                .multilineTextAlignment(.center)
                .padding(.top, 2)
        }
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity)
    }

    private var timerCard: some View {
        VStack(spacing: 13) {
            VoiceWaveformView(level: meterLevel, isActive: true)

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(VoiceCaptureFormatting.durationText(elapsed))
                    .font(.system(size: 34, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Color.danger)
                Text("/ \(VoiceCaptureFormatting.durationText(maxDuration))")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Color.tertiaryInk)
                Spacer(minLength: 6)
                HStack(spacing: 5) {
                    Circle()
                        .fill(Color.danger)
                        .frame(width: 7, height: 7)
                    Text("录音中")
                        .font(.system(size: 11, weight: .heavy, design: .rounded))
                        .foregroundStyle(Color.danger)
                }
            }

            ProgressView(
                value: min(max(elapsed, 0), max(maxDuration, 1)),
                total: max(maxDuration, 1)
            )
            .progressViewStyle(.linear)
            .tint(Color.danger)
            .scaleEffect(x: 1, y: 2.2, anchor: .center)
        }
        .padding(18)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Color.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(Color.danger.opacity(0.22), lineWidth: 1)
        )
        .shadow(color: Color.danger.opacity(0.07), radius: 16, x: 0, y: 8)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("录音计时 \(VoiceCaptureFormatting.durationText(elapsed))，最长 \(VoiceCaptureFormatting.durationText(maxDuration))")
    }
}

// MARK: - Transcript

/// Card showing the raw Whisper transcript above the parsed drafts.
@MainActor
struct VoiceTranscriptCard: View {
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "text.quote")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Color.brand)
                Text("转写原文")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.secondaryInk)
                Spacer(minLength: 4)
                Text("语音识别，可能有偏差")
                    .font(.system(size: 10.5, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.tertiaryInk)
            }
            Text(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "（暂无转写内容）" : text)
                .font(.system(size: 14.5, weight: .medium, design: .rounded))
                .foregroundStyle(Color.ink)
                .lineSpacing(4)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
        }
        .padding(15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .paperSurface(cornerRadius: 20)
    }
}

// MARK: - Review

/// One editable AI draft: priority gem, title, schedule / recurrence / reminder
/// rows, tags, and edit/delete actions. Pure presentation; the parent owns the
/// draft array and the TaskEditorView sheet.
@MainActor
struct VoiceReviewTaskCard: View {
    let draft: TaskDraft
    let definitions: [TagDefinition]
    let isDisabled: Bool
    let onEdit: () -> Void
    let onDelete: () -> Void

    private var tags: [TagDefinition] {
        TagCatalog.definitions(for: Set(draft.tagIDs), in: definitions)
    }

    private var displayTitle: String {
        draft.isValid ? draft.title : "未命名任务"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .top, spacing: 10) {
                PriorityGem(priority: draft.priority, size: 32)
                VStack(alignment: .leading, spacing: 4) {
                    Text(displayTitle)
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .foregroundStyle(draft.isValid ? Color.ink : Color.danger)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    if !draft.details.isEmpty {
                        Text(draft.details)
                            .font(.system(size: 12.5, weight: .medium, design: .rounded))
                            .foregroundStyle(Color.secondaryInk)
                            .lineSpacing(2)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if !draft.isValid {
                        HStack(spacing: 4) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 10, weight: .semibold))
                            Text("缺少标题，这项目前不会写入")
                                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        }
                        .foregroundStyle(Color.danger)
                    }
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                if !isDisabled { onEdit() }
            }

            VStack(alignment: .leading, spacing: 7) {
                metaRow(icon: "calendar", text: VoiceCaptureFormatting.scheduleText(for: draft))
                if let recurrence = VoiceCaptureFormatting.recurrenceText(for: draft) {
                    metaRow(icon: "repeat", text: "重复：\(recurrence)")
                }
                metaRow(icon: "bell", text: VoiceCaptureFormatting.reminderText(for: draft))
            }
            .contentShape(Rectangle())
            .onTapGesture {
                if !isDisabled { onEdit() }
            }

            if tags.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "tag")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.tertiaryInk)
                    Text("无标签")
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(Color.tertiaryInk)
                }
            } else {
                HStack(spacing: 6) {
                    Image(systemName: "tag")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.tertiaryInk)
                    ForEach(tags) { tag in
                        TagChip(name: tag.name, colorHex: tag.colorHex)
                    }
                }
            }

            Divider()
                .overlay(Color.hairline)

            HStack(spacing: 8) {
                Button(action: onEdit) {
                    Label("编辑", systemImage: "pencil")
                        .font(.system(size: 12.5, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.brand)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(Capsule().fill(Color.brandSoft))
                }
                .buttonStyle(SoftPressButtonStyle())
                .accessibilityLabel("编辑任务：\(displayTitle)")

                Button(action: onDelete) {
                    Label("删除", systemImage: "trash")
                        .font(.system(size: 12.5, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.danger)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(Capsule().fill(Color.danger.opacity(0.09)))
                }
                .buttonStyle(SoftPressButtonStyle())
                .accessibilityLabel("删除任务：\(displayTitle)")

                Spacer(minLength: 0)

                Text("请核对")
                    .font(.system(size: 10.5, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.tertiaryInk)
            }
            .opacity(isDisabled ? 0.45 : 1)
            .disabled(isDisabled)
        }
        .padding(15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .paperSurface(cornerRadius: 20)
    }

    private func metaRow(icon: String, text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color.brand)
                .frame(width: 14)
            Text(text)
                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                .foregroundStyle(Color.secondaryInk)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }
}
