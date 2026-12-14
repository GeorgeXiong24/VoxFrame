import Foundation
import Speech
import AVFoundation
import Observation

/// Native Apple Speech-to-Text engine (SFSpeechRecognizer + AVAudioEngine) tailored for Mandarin Chinese.
@Observable
@MainActor
final class SpeechRecognizerService {
    var isRecording: Bool = false
    var recognizedText: String = ""
    var errorMessage: String? = nil

    private let speechRecognizer = SFSpeechRecognizer(locale: Locale(identifier: "zh-CN"))
    private let audioEngine = AVAudioEngine()
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var didReceiveFinalResult: Bool = false

    func startRecording() async -> Bool {
        errorMessage = nil
        recognizedText = ""
        didReceiveFinalResult = false

        // Stop any active TTS playback before opening microphone
        TextToSpeechService.shared.stop()

        let hasPermission = await requestPermissions()
        guard hasPermission else {
            return false
        }

        guard let speechRecognizer, speechRecognizer.isAvailable else {
            errorMessage = "语音识别暂时不可用，请检查网络或直接打字输入哦。"
            return false
        }

        cleanupAudioSession()

        do {
            let audioSession = AVAudioSession.sharedInstance()
            try audioSession.setCategory(.record, mode: .measurement, options: .duckOthers)
            try audioSession.setActive(true, options: .notifyOthersOnDeactivation)

            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            if #available(iOS 16.0, *) {
                request.addsPunctuation = true
            }
            self.recognitionRequest = request

            let inputNode = audioEngine.inputNode
            inputNode.removeTap(onBus: 0)
            let recordingFormat = inputNode.outputFormat(forBus: 0)

            guard recordingFormat.sampleRate > 0 else {
                errorMessage = "麦克风暂时无法启动，请稍后再试。"
                cleanupAudioSession()
                return false
            }

            inputNode.installTap(onBus: 0, bufferSize: 1024, format: recordingFormat) { [weak request] buffer, _ in
                request?.append(buffer)
            }

            audioEngine.prepare()
            try audioEngine.start()
            isRecording = true

            recognitionTask = speechRecognizer.recognitionTask(with: request) { [weak self] result, error in
                Task { @MainActor [weak self] in
                    guard let self else { return }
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
        } catch {
            errorMessage = "启动语音输入失败，请再试一次或直接打字哦。"
            cleanupAudioSession()
            return false
        }
    }

    func stopRecordingAndFinalize() async -> String {
        guard isRecording || recognitionRequest != nil else {
            return recognizedText.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        isRecording = false

        if audioEngine.isRunning {
            audioEngine.stop()
        }
        audioEngine.inputNode.removeTap(onBus: 0)
        recognitionRequest?.endAudio()

        // Allow native recognizer a short window to flush the trailing syllable
        let deadline = Date().addingTimeInterval(0.32)
        while !didReceiveFinalResult && Date() < deadline {
            try? await Task.sleep(nanoseconds: 40_000_000)
        }

        let finalText = recognizedText.trimmingCharacters(in: .whitespacesAndNewlines)
        cleanupAudioSession()
        return finalText
    }

    func cancelRecording() {
        isRecording = false
        recognizedText = ""
        didReceiveFinalResult = true
        cleanupAudioSession()
    }

    private func cleanupAudioSession() {
        if audioEngine.isRunning {
            audioEngine.stop()
        }
        audioEngine.inputNode.removeTap(onBus: 0)
        recognitionRequest?.endAudio()
        recognitionRequest = nil
        recognitionTask?.cancel()
        recognitionTask = nil

        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func requestPermissions() async -> Bool {
        let speechStatus = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status)
            }
        }

        guard speechStatus == .authorized else {
            errorMessage = "请在手机「设置」中开启语音识别权限，就能直接说话转文字啦。"
            return false
        }

        let micGranted = await AVAudioApplication.requestRecordPermission()
        guard micGranted else {
            errorMessage = "请在手机「设置」中开启麦克风权限，方便您用说话代替打字。"
            return false
        }

        return true
    }
}
