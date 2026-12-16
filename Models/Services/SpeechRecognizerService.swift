import Foundation
import Speech
import AVFoundation
import Observation

/// Native Apple Speech-to-Text engine (SFSpeechRecognizer + AVAudioEngine) tailored for Mandarin Chinese.
/// Uses fresh AVAudioEngine initialization AFTER audio session activation to prevent the iOS 0Hz stale-inputNode bug
/// that intermittently occurs after TTS playback or audio route changes.
@Observable
@MainActor
final class SpeechRecognizerService {
    var isRecording: Bool = false
    var recognizedText: String = ""
    var errorMessage: String? = nil
    /// Normalized 0.0...1.0 live microphone amplitude for responsive waveform feedback.
    var audioLevel: CGFloat = 0.0

    private let speechRecognizer = SFSpeechRecognizer(locale: Locale(identifier: "zh-CN"))
    private var audioEngine: AVAudioEngine?
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var didReceiveFinalResult: Bool = false
    /// Monotonically increasing token so stale callbacks from cancelled tasks never corrupt a new recording.
    private var sessionGeneration: Int = 0
    /// Tracks whether `startRecording()` is currently mid-initialization (e.g. awaiting permission or audio route).
    private var isStarting: Bool = false

    func startRecording() async -> Bool {
        sessionGeneration += 1
        let currentGen = sessionGeneration
        isStarting = true
        defer {
            if sessionGeneration == currentGen {
                isStarting = false
            }
        }

        errorMessage = nil
        recognizedText = ""
        audioLevel = 0.0
        didReceiveFinalResult = false

        // Stop any active TTS playback before acquiring the microphone
        TextToSpeechService.shared.stop(deactivateSession: false)

        // Fast synchronous permission check avoids unnecessary async hops on every press
        let hasPermission = await ensurePermissions()
        guard hasPermission else {
            return false
        }

        // Abort cleanly if user already released or started a newer session while awaiting permissions
        guard !Task.isCancelled, sessionGeneration == currentGen else {
            return false
        }

        guard let speechRecognizer, speechRecognizer.isAvailable else {
            errorMessage = "语音识别暂时不可用，请检查网络或直接打字输入哦。"
            return false
        }

        // Tear down any leftover engine/task WITHOUT touching a new engine's inputNode yet
        teardownRecognitionOnly()

        // Try activating audio session + starting fresh AVAudioEngine (retry once if hardware is still releasing TTS route)
        for attempt in 0..<2 {
            guard !Task.isCancelled, sessionGeneration == currentGen else {
                cleanupAudioSession(deactivate: true)
                return false
            }

            do {
                let started = try startEngineAndRecognition(
                    speechRecognizer: speechRecognizer,
                    generation: currentGen
                )
                if started {
                    return true
                }
            } catch {
                teardownRecognitionOnly()
                if attempt == 1 {
                    errorMessage = "启动语音输入失败，请再试一次或直接打字哦。"
                    cleanupAudioSession(deactivate: true)
                    return false
                }
            }

            // Brief pause to allow iOS audio daemon to finish releasing playback route, then retry once
            try? await Task.sleep(nanoseconds: 90_000_000)
        }

        errorMessage = "麦克风暂时无法启动，请稍后再试。"
        cleanupAudioSession(deactivate: true)
        return false
    }

    private func startEngineAndRecognition(
        speechRecognizer: SFSpeechRecognizer,
        generation: Int
    ) throws -> Bool {
        let audioSession = AVAudioSession.sharedInstance()

        // Prefer .playAndRecord with Bluetooth + speaker support so switching from TTS (.playback)
        // never stalls the audio route; fall back to .record if needed.
        do {
            try audioSession.setCategory(
                .playAndRecord,
                mode: .measurement,
                options: [.defaultToSpeaker, .allowBluetoothHFP, .duckOthers]
            )
        } catch {
            try audioSession.setCategory(.record, mode: .measurement, options: .duckOthers)
        }
        try audioSession.setActive(true, options: .notifyOthersOnDeactivation)

        // Always construct a fresh AVAudioEngine AFTER setting the active recording audio session,
        // so inputNode reads the live hardware sample rate instead of a stale 0Hz cached format.
        let engine = AVAudioEngine()
        let inputNode = engine.inputNode
        let hardwareFormat = inputNode.inputFormat(forBus: 0)
        let outputFormat = inputNode.outputFormat(forBus: 0)

        let recordingFormat: AVAudioFormat
        if outputFormat.sampleRate > 0 && outputFormat.channelCount > 0 {
            recordingFormat = outputFormat
        } else if hardwareFormat.sampleRate > 0 && hardwareFormat.channelCount > 0 {
            recordingFormat = hardwareFormat
        } else {
            // Hardware route not ready yet (e.g., transitioning out of playback) -> let caller retry
            return false
        }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        if #available(iOS 16.0, *) {
            request.addsPunctuation = true
        }

        self.audioEngine = engine
        self.recognitionRequest = request

        inputNode.removeTap(onBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: recordingFormat) { [weak request, weak self] buffer, _ in
            request?.append(buffer)

            // Compute lightweight RMS amplitude for natural waveform animation
            if let channelData = buffer.floatChannelData?[0] {
                let frameLength = Int(buffer.frameLength)
                if frameLength > 0 {
                    var sum: Float = 0
                    let strideStep = max(1, frameLength / 64)
                    var count = 0
                    var i = 0
                    while i < frameLength {
                        let sample = channelData[i]
                        sum += sample * sample
                        count += 1
                        i += strideStep
                    }
                    let rms = sqrt(sum / Float(max(count, 1)))
                    // Map typical speech RMS (0.01...0.22) smoothly to 0...1
                    let normalized = CGFloat(min(1.0, max(0.0, (rms - 0.008) / 0.14)))
                    Task { @MainActor [weak self] in
                        guard let self, self.sessionGeneration == generation, self.isRecording else { return }
                        self.audioLevel = self.audioLevel * 0.55 + normalized * 0.45
                    }
                }
            }
        }

        engine.prepare()
        try engine.start()
        isRecording = true

        recognitionTask = speechRecognizer.recognitionTask(with: request) { [weak self] result, error in
            Task { @MainActor [weak self] in
                guard let self, self.sessionGeneration == generation else { return }
                if let result {
                    self.recognizedText = result.bestTranscription.formattedString
                    if result.isFinal {
                        self.didReceiveFinalResult = true
                    }
                }
                if error != nil {
                    self.didReceiveFinalResult = true
                }
            }
        }

        return true
    }

    func stopRecordingAndFinalize() async -> String {
        let activeGen = sessionGeneration

        guard isRecording || recognitionRequest != nil else {
            // Invalidate any in-flight startRecording() that hasn't finished yet
            sessionGeneration += 1
            isStarting = false
            audioLevel = 0.0
            cleanupAudioSession(deactivate: true)
            return recognizedText.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        isRecording = false
        audioLevel = 0.0

        if let engine = audioEngine {
            if engine.isRunning {
                engine.stop()
            }
            engine.inputNode.removeTap(onBus: 0)
        }
        recognitionRequest?.endAudio()

        // Allow native recognizer a short window to flush the trailing syllable
        let deadline = Date().addingTimeInterval(0.32)
        while !didReceiveFinalResult && Date() < deadline && sessionGeneration == activeGen {
            try? await Task.sleep(nanoseconds: 35_000_000)
        }

        let finalText = recognizedText.trimmingCharacters(in: .whitespacesAndNewlines)
        // Advance generation only if no newer session started during the flush window
        if sessionGeneration == activeGen {
            sessionGeneration += 1
            cleanupAudioSession(deactivate: true)
        }
        return finalText
    }

    func cancelRecording() {
        sessionGeneration += 1
        isStarting = false
        isRecording = false
        audioLevel = 0.0
        recognizedText = ""
        didReceiveFinalResult = true
        cleanupAudioSession(deactivate: true)
    }

    private func teardownRecognitionOnly() {
        if let engine = audioEngine {
            if engine.isRunning {
                engine.stop()
            }
            engine.inputNode.removeTap(onBus: 0)
            engine.reset()
        }
        audioEngine = nil

        recognitionRequest?.endAudio()
        recognitionRequest = nil

        recognitionTask?.cancel()
        recognitionTask = nil
    }

    private func cleanupAudioSession(deactivate: Bool) {
        teardownRecognitionOnly()
        if deactivate {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    /// Checks permissions synchronously first to avoid async dispatch latency when already granted.
    private func ensurePermissions() async -> Bool {
        let currentSpeechStatus = SFSpeechRecognizer.authorizationStatus()
        let finalSpeechStatus: SFSpeechRecognizerAuthorizationStatus

        if currentSpeechStatus == .authorized {
            finalSpeechStatus = .authorized
        } else if currentSpeechStatus == .notDetermined {
            finalSpeechStatus = await withCheckedContinuation { continuation in
                SFSpeechRecognizer.requestAuthorization { status in
                    continuation.resume(returning: status)
                }
            }
        } else {
            finalSpeechStatus = currentSpeechStatus
        }

        guard finalSpeechStatus == .authorized else {
            errorMessage = "请在手机「设置」中开启语音识别权限，就能直接说话转文字啦。"
            return false
        }

        let currentMicStatus = AVAudioApplication.shared.recordPermission
        let micGranted: Bool
        if currentMicStatus == .granted {
            micGranted = true
        } else if currentMicStatus == .undetermined {
            micGranted = await AVAudioApplication.requestRecordPermission()
        } else {
            micGranted = false
        }

        guard micGranted else {
            errorMessage = "请在手机「设置」中开启麦克风权限，方便您用说话代替打字。"
            return false
        }

        return true
    }
}
