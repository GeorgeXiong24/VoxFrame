import Foundation
import Speech
import AVFoundation
import Observation

/// Result returned when finishing a voice capture, carrying both the recognized transcript
/// and the optional locally recorded `.m4a` original elder voice file.
struct SpeechCaptureResult {
    let transcript: String
    let tempAudioURL: URL?
    let duration: TimeInterval
}

/// Native Apple Speech-to-Text engine (SFSpeechRecognizer + AVAudioEngine) tailored for Mandarin Chinese.
/// Uses fresh AVAudioEngine initialization AFTER audio session activation to prevent the iOS 0Hz stale-inputNode bug,
/// and simultaneously records the elder's real voice to a lightweight `.m4a` file without grabbing a second mic stream.
@Observable
@MainActor
final class SpeechRecognizerService {
    var isRecording: Bool = false
    var recognizedText: String = ""
    var errorMessage: String? = nil
    /// Normalized 0.0...1.0 live microphone amplitude for responsive waveform feedback.
    var audioLevel: CGFloat = 0.0
    /// Elapsed recording duration in seconds (useful in hands-free talk mode).
    var elapsedSeconds: TimeInterval = 0.0
    /// Gently turns true in hands-free mode once the elder has spoken and paused silently for ~3.5s.
    var isSilencePauseSuggested: Bool = false

    private let speechRecognizer = SFSpeechRecognizer(locale: Locale(identifier: "zh-CN"))
    private var audioEngine: AVAudioEngine?
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var didReceiveFinalResult: Bool = false
    /// Monotonically increasing token so stale callbacks from cancelled tasks never corrupt a new recording.
    private var sessionGeneration: Int = 0
    /// Tracks whether `startRecording()` is currently mid-initialization (e.g. awaiting permission or audio route).
    private var isStarting: Bool = false

    // Original voice recording state (thread-safe via dedicated serial queue, non-MainActor box)
    private final class AudioFileBox: @unchecked Sendable {
        var file: AVAudioFile?
    }
    private let audioFileQueue = DispatchQueue(label: "com.voxframe.voiceCaptureWriter", qos: .utility)
    private let audioFileBox = AudioFileBox()
    private var activeTempAudioURL: URL?
    private var recordingStartTime: Date?
    private var lastSpeechActivityTime: Date?
    private var hasDetectedSpeechActivity: Bool = false
    private var durationTimerTask: Task<Void, Never>?

    func startRecording(captureOriginalAudio: Bool = true) async -> Bool {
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
        elapsedSeconds = 0.0
        isSilencePauseSuggested = false
        hasDetectedSpeechActivity = false
        didReceiveFinalResult = false

        // Stop any active TTS playback before acquiring the microphone
        TextToSpeechService.shared.stop(deactivateSession: false)

        let hasPermission = await ensurePermissions()
        guard hasPermission else {
            return false
        }

        guard !Task.isCancelled, sessionGeneration == currentGen else {
            return false
        }

        guard let speechRecognizer, speechRecognizer.isAvailable else {
            errorMessage = "语音识别暂时不可用，请检查网络或直接打字输入哦。"
            return false
        }

        teardownRecognitionOnly(discardAudioFile: true)

        for attempt in 0..<2 {
            guard !Task.isCancelled, sessionGeneration == currentGen else {
                cleanupAudioSession(deactivate: true, discardAudioFile: true)
                return false
            }

            do {
                let started = try startEngineAndRecognition(
                    speechRecognizer: speechRecognizer,
                    generation: currentGen,
                    captureOriginalAudio: captureOriginalAudio
                )
                if started {
                    return true
                }
            } catch {
                teardownRecognitionOnly(discardAudioFile: true)
                if attempt == 1 {
                    errorMessage = "启动语音输入失败，请再试一次或直接打字哦。"
                    cleanupAudioSession(deactivate: true, discardAudioFile: true)
                    return false
                }
            }

            try? await Task.sleep(nanoseconds: 90_000_000)
        }

        errorMessage = "麦克风暂时无法启动，请稍后再试。"
        cleanupAudioSession(deactivate: true, discardAudioFile: true)
        return false
    }

    private func startEngineAndRecognition(
        speechRecognizer: SFSpeechRecognizer,
        generation: Int,
        captureOriginalAudio: Bool
    ) throws -> Bool {
        let audioSession = AVAudioSession.sharedInstance()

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
            return false
        }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        if #available(iOS 16.0, *) {
            request.addsPunctuation = true
        }

        // Prepare optional simultaneous `.m4a` AAC capture file on the same hardware tap
        var fileForTap: AVAudioFile? = nil
        var tempURL: URL? = nil
        if captureOriginalAudio {
            let candidateURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("vox_raw_\(UUID().uuidString).m4a")
            let fileSettings: [String: Any] = [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: recordingFormat.sampleRate,
                AVNumberOfChannelsKey: Int(recordingFormat.channelCount),
                AVEncoderBitRateKey: 48_000
            ]
            if let audioFile = try? AVAudioFile(
                forWriting: candidateURL,
                settings: fileSettings,
                commonFormat: recordingFormat.commonFormat,
                interleaved: recordingFormat.isInterleaved
            ) {
                fileForTap = audioFile
                tempURL = candidateURL
            }
        }

        self.audioEngine = engine
        self.recognitionRequest = request
        self.activeTempAudioURL = tempURL
        let fileBox = self.audioFileBox
        self.audioFileQueue.sync {
            fileBox.file = fileForTap
        }

        let writeQueue = self.audioFileQueue
        inputNode.removeTap(onBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: recordingFormat) { [weak request, weak self] buffer, _ in
            request?.append(buffer)

            // Copy PCM buffer asynchronously to the `.m4a` writer queue so audio capture thread never stalls
            if fileForTap != nil,
               let pcmCopy = AVAudioPCMBuffer(pcmFormat: buffer.format, frameCapacity: buffer.frameLength) {
                pcmCopy.frameLength = buffer.frameLength
                if let srcFloat = buffer.floatChannelData, let dstFloat = pcmCopy.floatChannelData {
                    let channels = Int(buffer.format.channelCount)
                    let bytes = Int(buffer.frameLength) * MemoryLayout<Float>.size
                    for ch in 0..<channels {
                        memcpy(dstFloat[ch], srcFloat[ch], bytes)
                    }
                    writeQueue.async {
                        try? fileBox.file?.write(from: pcmCopy)
                    }
                }
            }

            // Compute lightweight RMS amplitude for natural waveform & pause awareness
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
                    let normalized = CGFloat(min(1.0, max(0.0, (rms - 0.008) / 0.14)))
                    Task { @MainActor [weak self] in
                        guard let self, self.sessionGeneration == generation, self.isRecording else { return }
                        self.audioLevel = self.audioLevel * 0.55 + normalized * 0.45
                        if normalized > 0.14 {
                            self.hasDetectedSpeechActivity = true
                            self.lastSpeechActivityTime = Date()
                            if self.isSilencePauseSuggested {
                                self.isSilencePauseSuggested = false
                            }
                        }
                    }
                }
            }
        }

        engine.prepare()
        try engine.start()
        isRecording = true
        recordingStartTime = Date()
        lastSpeechActivityTime = Date()
        startDurationAndPauseMonitor(generation: generation)

        recognitionTask = speechRecognizer.recognitionTask(with: request) { [weak self] result, error in
            Task { @MainActor [weak self] in
                guard let self, self.sessionGeneration == generation else { return }
                if let result {
                    let nextText = result.bestTranscription.formattedString
                    if nextText != self.recognizedText && !nextText.isEmpty {
                        self.hasDetectedSpeechActivity = true
                        self.lastSpeechActivityTime = Date()
                        self.isSilencePauseSuggested = false
                    }
                    self.recognizedText = nextText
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

    private func startDurationAndPauseMonitor(generation: Int) {
        durationTimerTask?.cancel()
        durationTimerTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 250_000_000)
                guard let self else { return }
                guard self.isRecording, self.sessionGeneration == generation else { return }
                if let start = self.recordingStartTime {
                    self.elapsedSeconds = Date().timeIntervalSince(start)
                }
                if self.hasDetectedSpeechActivity,
                   !self.recognizedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                   let lastActivity = self.lastSpeechActivityTime,
                   Date().timeIntervalSince(lastActivity) >= 3.5 {
                    self.isSilencePauseSuggested = true
                }
            }
        }
    }

    /// Stops recording and returns both the final transcript and the captured temporary `.m4a` voice URL.
    func stopRecordingAndCapture() async -> SpeechCaptureResult {
        let activeGen = sessionGeneration
        durationTimerTask?.cancel()
        durationTimerTask = nil

        let duration = recordingStartTime.map { max(0.2, Date().timeIntervalSince($0)) } ?? elapsedSeconds

        guard isRecording || recognitionRequest != nil else {
            sessionGeneration += 1
            isStarting = false
            audioLevel = 0.0
            isSilencePauseSuggested = false
            let text = recognizedText.trimmingCharacters(in: .whitespacesAndNewlines)
            cleanupAudioSession(deactivate: true, discardAudioFile: true)
            return SpeechCaptureResult(transcript: text, tempAudioURL: nil, duration: duration)
        }

        isRecording = false
        audioLevel = 0.0
        isSilencePauseSuggested = false

        if let engine = audioEngine {
            if engine.isRunning {
                engine.stop()
            }
            engine.inputNode.removeTap(onBus: 0)
        }
        recognitionRequest?.endAudio()

        // Flush and finalize `.m4a` audio file cleanly on the writer queue
        let capturedURL = activeTempAudioURL
        activeTempAudioURL = nil
        let boxToClose = self.audioFileBox
        audioFileQueue.sync {
            boxToClose.file = nil
        }

        // Allow native recognizer a short window to flush the trailing syllable
        let deadline = Date().addingTimeInterval(0.32)
        while !didReceiveFinalResult && Date() < deadline && sessionGeneration == activeGen {
            try? await Task.sleep(nanoseconds: 35_000_000)
        }

        let finalText = recognizedText.trimmingCharacters(in: .whitespacesAndNewlines)
        if sessionGeneration == activeGen {
            sessionGeneration += 1
            cleanupAudioSession(deactivate: true, discardAudioFile: false)
        }

        // Discard tiny or empty recordings so we only keep meaningful original elder voice clips
        var validAudioURL: URL? = nil
        if let capturedURL, !finalText.isEmpty, duration >= 0.45,
           let attrs = try? FileManager.default.attributesOfItem(atPath: capturedURL.path),
           let size = attrs[.size] as? Int64, size > 1024 {
            validAudioURL = capturedURL
        } else if let capturedURL {
            try? FileManager.default.removeItem(at: capturedURL)
        }

        return SpeechCaptureResult(
            transcript: finalText,
            tempAudioURL: validAudioURL,
            duration: duration
        )
    }

    /// Convenience wrapper when caller only needs the recognized transcript (deletes any temp audio file).
    func stopRecordingAndFinalize() async -> String {
        let result = await stopRecordingAndCapture()
        if let tempURL = result.tempAudioURL {
            try? FileManager.default.removeItem(at: tempURL)
        }
        return result.transcript
    }

    func cancelRecording() {
        sessionGeneration += 1
        durationTimerTask?.cancel()
        durationTimerTask = nil
        isStarting = false
        isRecording = false
        audioLevel = 0.0
        elapsedSeconds = 0.0
        isSilencePauseSuggested = false
        recognizedText = ""
        didReceiveFinalResult = true
        cleanupAudioSession(deactivate: true, discardAudioFile: true)
    }

    private func teardownRecognitionOnly(discardAudioFile: Bool) {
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

        let urlToDiscard = discardAudioFile ? activeTempAudioURL : nil
        if discardAudioFile {
            activeTempAudioURL = nil
        }
        let boxToClear = self.audioFileBox
        audioFileQueue.sync {
            boxToClear.file = nil
        }
        if let urlToDiscard {
            try? FileManager.default.removeItem(at: urlToDiscard)
        }
    }

    private func cleanupAudioSession(deactivate: Bool, discardAudioFile: Bool) {
        teardownRecognitionOnly(discardAudioFile: discardAudioFile)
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
