import AVFAudio
import AVFoundation
import AudioToolbox
import Foundation
import Observation

/// User-facing failures while preparing or running a recording. The view maps
/// `.permissionDenied` to a "go to Settings" recovery screen.
enum AudioRecorderError: LocalizedError, Equatable, Sendable {
    case permissionDenied
    case sessionUnavailable(String)
    case startFailed
    case noRecording

    var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return "未获得麦克风权限。请前往“设置”>“DayFlow”开启麦克风访问后再试。"
        case .sessionUnavailable(let detail):
            if detail.isEmpty {
                return "无法启动录音设备，请检查是否正在通话或音频被其他应用占用，然后重试。"
            }
            return "无法启动录音设备，请检查是否正在通话或音频被其他应用占用，然后重试。（\(detail)）"
        case .startFailed:
            return "录音启动失败，请稍后重试。"
        case .noRecording:
            return "还没有可用的录音，请重新录制。"
        }
    }
}

/// Owns the whole AVAudioRecorder lifecycle for the voice capture flow.
///
/// - Runs on the main actor; all observable state changes and callbacks happen
///   on the main thread, so SwiftUI never observes torn state.
/// - Records mono AAC into a temporary `.m4a` file in the app's tmp directory.
/// - Stops itself at `maxDuration` (180 s by default) and calls `onAutoStop`.
/// - Keeps the finished file available after `stop()` so the caller can retry
///   transcription; `discardRecordingFile()` / `cancel()` delete it.
@MainActor
@Observable
final class AudioRecorder: NSObject, AVAudioRecorderDelegate {
    /// Recordings are capped at three minutes: comfortably inside Groq's upload
    /// limit and short enough that a forgotten session does not run all day.
    static let defaultMaxDuration: TimeInterval = 180

    private(set) var isRecording = false
    private(set) var elapsed: TimeInterval = 0
    /// Normalized 0...1 input level for the waveform animation.
    private(set) var meterLevel: Double = 0
    /// URL of the latest recording. It survives `stop()` for retry, and is
    /// removed by `discardRecordingFile()` or `cancel()`.
    private(set) var currentRecordingURL: URL?

    /// Called on the main actor when the recorder stops by itself (max duration
    /// reached or the system finished the recording successfully). The caller
    /// should immediately transcribe `currentRecordingURL`.
    @ObservationIgnored var onAutoStop: (() -> Void)?
    /// Called on the main actor when the system interrupts recording and the
    /// file could not be used. The message is a ready-to-show Chinese string.
    @ObservationIgnored var onRecordingFailed: ((String) -> Void)?
    @ObservationIgnored var maxDuration: TimeInterval = AudioRecorder.defaultMaxDuration

    @ObservationIgnored private var recorder: AVAudioRecorder?
    @ObservationIgnored private var tickTask: Task<Void, Never>?
    @ObservationIgnored private var startedAt: Date?

    override init() {
        super.init()
    }

    var hasRecordingFile: Bool {
        guard let currentRecordingURL else { return false }
        return FileManager.default.fileExists(atPath: currentRecordingURL.path)
    }

    // MARK: - Control

    /// Requests microphone permission (iOS 17 `AVAudioApplication`), configures
    /// the audio session and starts recording into a fresh m4a temp file.
    func start() async throws {
        guard !isRecording else { return }
        cancel()

        try Task.checkCancellation()
        guard await Self.requestMicrophonePermission() else {
            throw AudioRecorderError.permissionDenied
        }
        try Task.checkCancellation()

        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.record, mode: .default, options: [])
            try session.setActive(true)
        } catch {
            throw AudioRecorderError.sessionUnavailable(error.localizedDescription)
        }

        let url = Self.makeTemporaryFileURL()
        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
            AVSampleRateKey: 44_100.0,
            AVNumberOfChannelsKey: 1,
            AVEncoderBitRateKey: 96_000,
            AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
        ]

        do {
            let audioRecorder = try AVAudioRecorder(url: url, settings: settings)
            audioRecorder.isMeteringEnabled = true
            audioRecorder.delegate = self
            _ = audioRecorder.prepareToRecord()
            guard audioRecorder.record() else {
                try? FileManager.default.removeItem(at: url)
                try? session.setActive(false, options: [.notifyOthersOnDeactivation])
                throw AudioRecorderError.startFailed
            }
            // A cancellation that arrives after this point is handled by the
            // caller (`Task.isCancelled` -> `recorder.cancel()`), which stops
            // the recorder and removes the temp file.
            recorder = audioRecorder
            currentRecordingURL = url
            startedAt = Date()
            elapsed = 0
            meterLevel = 0
            isRecording = true
            startTicking()
        } catch let error as AudioRecorderError {
            throw error
        } catch is CancellationError {
            try? FileManager.default.removeItem(at: url)
            try? session.setActive(false, options: [.notifyOthersOnDeactivation])
            throw CancellationError()
        } catch {
            try? FileManager.default.removeItem(at: url)
            try? session.setActive(false, options: [.notifyOthersOnDeactivation])
            throw AudioRecorderError.sessionUnavailable(error.localizedDescription)
        }
    }

    /// Stops recording (if needed) and returns the URL of the usable m4a file.
    /// Returns `nil` when no file exists. The file is kept for a transcription
    /// retry until `discardRecordingFile()` / `cancel()` is called.
    @discardableResult
    func stop() -> URL? {
        if isRecording {
            finishRecording()
        }
        return hasRecordingFile ? currentRecordingURL : nil
    }

    /// Stops recording, resets the timer/meter and deletes the temp file. Safe
    /// to call at any time (including while idle or after a failure).
    func cancel() {
        stopTicking()
        if let recorder {
            recorder.stop()
        }
        recorder = nil
        startedAt = nil
        isRecording = false
        elapsed = 0
        meterLevel = 0
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
        deleteCurrentFile()
    }

    /// Deletes the recording now that it has been transcribed successfully.
    func discardRecordingFile() {
        guard !isRecording else { return }
        deleteCurrentFile()
        elapsed = 0
        meterLevel = 0
    }

    // MARK: - Permission

    private static func requestMicrophonePermission() async -> Bool {
        switch AVAudioApplication.shared.recordPermission {
        case .granted:
            return true
        case .denied:
            return false
        case .undetermined:
            return await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
                AVAudioApplication.requestRecordPermission { granted in
                    continuation.resume(returning: granted)
                }
            }
        @unknown default:
            return false
        }
    }

    // MARK: - Metering and auto-stop

    private func startTicking() {
        stopTicking()
        tickTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .milliseconds(80))
                } catch {
                    break
                }
                guard let self, !Task.isCancelled, self.isRecording else { break }
                self.refreshMeter()
                guard let start = self.startedAt else { break }
                let measured = Date().timeIntervalSince(start)
                self.elapsed = min(max(measured, 0), self.maxDuration)
                if measured >= self.maxDuration {
                    self.finishRecording()
                    self.onAutoStop?()
                    break
                }
            }
        }
    }

    private func stopTicking() {
        tickTask?.cancel()
        tickTask = nil
    }

    private func refreshMeter() {
        guard let recorder else { return }
        recorder.updateMeters()
        let decibels = Double(recorder.averagePower(forChannel: 0))
        let normalized = min(max((decibels + 54.0) / 54.0, 0.0), 1.0)
        let shaped = pow(normalized, 1.4)
        meterLevel = min(max(meterLevel * 0.42 + shaped * 0.58, 0.0), 1.0)
    }

    /// Stops the underlying recorder without deleting the file. `isRecording`
    /// is cleared before calling `stop()` so the delegate callback for our own
    /// stop is ignored.
    private func finishRecording() {
        stopTicking()
        if isRecording, let start = startedAt {
            elapsed = min(max(Date().timeIntervalSince(start), elapsed), maxDuration)
        }
        isRecording = false
        let activeRecorder = recorder
        recorder = nil
        startedAt = nil
        meterLevel = 0
        activeRecorder?.stop()
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
    }

    private func handleExternalFinish(success: Bool) {
        guard isRecording else { return }
        finishRecording()
        if success {
            onAutoStop?()
        } else {
            deleteCurrentFile()
            elapsed = 0
            onRecordingFailed?("录音被系统中断了。请检查是否正在通话，或麦克风是否被其他应用占用，然后重试。")
        }
    }

    // MARK: - Files

    private static func makeTemporaryFileURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("dayflow-voice-\(UUID().uuidString).m4a")
    }

    private func deleteCurrentFile() {
        if let url = currentRecordingURL {
            try? FileManager.default.removeItem(at: url)
        }
        currentRecordingURL = nil
    }

    // MARK: - AVAudioRecorderDelegate

    /// The delegate is not main-actor isolated; hop to the main actor before
    /// touching observable state. The identity check ignores the callback for
    /// a stop we initiated ourselves (`finishRecording` clears `self.recorder`
    /// before calling `stop()`) and any late callback from a previous recorder.
    nonisolated func audioRecorderDidFinishRecording(_ recorder: AVAudioRecorder, successfully flag: Bool) {
        Task { @MainActor [weak self, weak recorder] in
            guard let self, let recorder, self.recorder === recorder else { return }
            self.handleExternalFinish(success: flag)
        }
    }
}
