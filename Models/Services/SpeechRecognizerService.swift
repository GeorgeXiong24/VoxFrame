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

    private var cachedRecognizer: SFSpeechRecognizer?
    private var cachedLocaleID: String?

    private var speechRecognizer: SFSpeechRecognizer? {
        let locale = AppLanguageSettings.shared.language.locale
        if cachedLocaleID != locale.identifier || cachedRecognizer == nil {
            cachedLocaleID = locale.identifier
            cachedRecognizer = SFSpeechRecognizer(locale: locale)
        }
        return cachedRecognizer
    }

    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var didReceiveFinalResult: Bool = false
    /// Monotonically increasing token so stale callbacks from cancelled tasks never corrupt a new recording.
    private var sessionGeneration: Int = 0
    /// Tracks whether `startRecording()` is currently mid-initialization (e.g. awaiting permission or audio route).
    private var isStarting: Bool = false

    private struct SendableRequestBox: @unchecked Sendable {
        let request: SFSpeechAudioBufferRecognitionRequest
    }

    /// Dedicated off-main-thread runtime for blocking AVAudioSession / AVAudioEngine setup & teardown,
    /// keeping the UI thread 100% responsive (zero animation freeze when hold-to-speak activates).
    private final class AudioCaptureRuntime: @unchecked Sendable {
        private let engineQueue = DispatchQueue(label: "com.voxframe.audioEngine", qos: .userInteractive)
        private let fileQueue = DispatchQueue(label: "com.voxframe.voiceCaptureWriter", qos: .utility)
        private var audioEngine: AVAudioEngine?
        private var audioFile: AVAudioFile?
        private var activeTempAudioURL: URL?

        func startCapture(
            requestBox: SendableRequestBox,
            captureOriginalAudio: Bool,
            onAmplitude: @escaping @Sendable (CGFloat) -> Void
        ) async throws -> Bool {
            try await withCheckedThrowingContinuation { continuation in
                engineQueue.async {
                    do {
                        let started = try self.startCaptureSync(
                            request: requestBox.request,
                            captureOriginalAudio: captureOriginalAudio,
                            onAmplitude: onAmplitude
                        )
                        continuation.resume(returning: started)
                    } catch {
                        continuation.resume(throwing: error)
                    }
                }
            }
        }

        private func startCaptureSync(
            request: SFSpeechAudioBufferRecognitionRequest,
            captureOriginalAudio: Bool,
            onAmplitude: @escaping @Sendable (CGFloat) -> Void
        ) throws -> Bool {
            teardownEngineSync(discardAudioFile: true)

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
                if let createdFile = try? AVAudioFile(
                    forWriting: candidateURL,
                    settings: fileSettings,
                    commonFormat: recordingFormat.commonFormat,
                    interleaved: recordingFormat.isInterleaved
                ) {
                    fileForTap = createdFile
                    tempURL = candidateURL
                }
            }

            self.audioEngine = engine
            self.activeTempAudioURL = tempURL
            self.fileQueue.sync {
                self.audioFile = fileForTap
            }

            let writeQueue = self.fileQueue
            let hasFile = (fileForTap != nil)
            inputNode.removeTap(onBus: 0)
            inputNode.installTap(onBus: 0, bufferSize: 1024, format: recordingFormat) { [weak request, weak self] buffer, _ in
                request?.append(buffer)

                if hasFile,
                   let self,
                   let pcmCopy = AVAudioPCMBuffer(pcmFormat: buffer.format, frameCapacity: buffer.frameLength) {
                    pcmCopy.frameLength = buffer.frameLength
                    if let srcFloat = buffer.floatChannelData, let dstFloat = pcmCopy.floatChannelData {
                        let channels = Int(buffer.format.channelCount)
                        let bytes = Int(buffer.frameLength) * MemoryLayout<Float>.size
                        for ch in 0..<channels {
                            memcpy(dstFloat[ch], srcFloat[ch], bytes)
                        }
                        writeQueue.async {
                            try? self.audioFile?.write(from: pcmCopy)
                        }
                    }
                }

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
                        onAmplitude(normalized)
                    }
                }
            }

            engine.prepare()
            try engine.start()
            return true
        }

        func stopAndFlushCapturedFile() async -> URL? {
            await withCheckedContinuation { continuation in
                engineQueue.async {
                    if let engine = self.audioEngine {
                        if engine.isRunning {
                            engine.stop()
                        }
                        engine.inputNode.removeTap(onBus: 0)
                        engine.reset()
                    }
                    self.audioEngine = nil

                    let capturedURL = self.activeTempAudioURL
                    self.activeTempAudioURL = nil
                    self.fileQueue.sync {
                        self.audioFile = nil
                    }
                    continuation.resume(returning: capturedURL)
                }
            }
        }

        func cleanupAsync(deactivate: Bool, discardAudioFile: Bool) {
            engineQueue.async {
                self.teardownEngineSync(discardAudioFile: discardAudioFile)
                if deactivate {
                    try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
                }
            }
        }

        private func teardownEngineSync(discardAudioFile: Bool) {
            if let engine = audioEngine {
                if engine.isRunning {
                    engine.stop()
                }
                engine.inputNode.removeTap(onBus: 0)
                engine.reset()
            }
            audioEngine = nil

            let urlToDiscard = discardAudioFile ? activeTempAudioURL : nil
            if discardAudioFile {
                activeTempAudioURL = nil
            }
            fileQueue.sync {
                self.audioFile = nil
            }
            if let urlToDiscard {
                try? FileManager.default.removeItem(at: urlToDiscard)
            }
        }
    }

    private let audioRuntime = AudioCaptureRuntime()
    private var recordingStartTime: Date?
    private var lastSpeechActivityTime: Date?
    private var hasDetectedSpeechActivity: Bool = false
    private var durationTimerTask: Task<Void, Never>?

    /// Lazily warms the cached SFSpeechRecognizer XPC connection when permission is already granted
    /// (never prompts for permissions or touches the microphone).
    func warmUpIfPermitted() {
        guard SFSpeechRecognizer.authorizationStatus() == .authorized else { return }
        _ = speechRecognizer
    }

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
            errorMessage = L("语音识别暂时不可用，请检查网络或直接打字输入哦。", "Speech recognition is unavailable right now. Please check your connection or type instead.")
            return false
        }

        teardownRecognitionOnly(discardAudioFile: true)

        for attempt in 0..<2 {
            guard !Task.isCancelled, sessionGeneration == currentGen else {
                cleanupAudioSession(deactivate: true, discardAudioFile: true)
                return false
            }

            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            if #available(iOS 16.0, *) {
                request.addsPunctuation = true
            }
            self.recognitionRequest = request
            let requestBox = SendableRequestBox(request: request)

            do {
                let started = try await audioRuntime.startCapture(
                    requestBox: requestBox,
                    captureOriginalAudio: captureOriginalAudio
                ) { [weak self] normalized in
                    Task { @MainActor [weak self] in
                        guard let self, self.sessionGeneration == currentGen, self.isRecording else { return }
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

                guard !Task.isCancelled, sessionGeneration == currentGen else {
                    request.endAudio()
                    if self.recognitionRequest === request {
                        self.recognitionRequest = nil
                    }
                    audioRuntime.cleanupAsync(deactivate: true, discardAudioFile: true)
                    return false
                }

                if started {
                    isRecording = true
                    recordingStartTime = Date()
                    lastSpeechActivityTime = Date()
                    startDurationAndPauseMonitor(generation: currentGen)

                    recognitionTask = speechRecognizer.recognitionTask(with: request) { [weak self] result, error in
                        Task { @MainActor [weak self] in
                            guard let self, self.sessionGeneration == currentGen else { return }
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
            } catch {
                teardownRecognitionOnly(discardAudioFile: true)
                if attempt == 1 {
                    errorMessage = L("启动语音输入失败，请再试一次或直接打字哦。", "Couldn't start voice input. Please try again or type instead.")
                    cleanupAudioSession(deactivate: true, discardAudioFile: true)
                    return false
                }
            }

            try? await Task.sleep(nanoseconds: 90_000_000)
        }

        errorMessage = L("麦克风暂时无法启动，请稍后再试。", "Microphone couldn't start right now. Please try again shortly.")
        cleanupAudioSession(deactivate: true, discardAudioFile: true)
        return false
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

        // Stop AVAudioEngine & flush `.m4a` audio file cleanly off-main-thread
        let capturedURL = await audioRuntime.stopAndFlushCapturedFile()
        recognitionRequest?.endAudio()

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
        recognitionRequest?.endAudio()
        recognitionRequest = nil

        recognitionTask?.cancel()
        recognitionTask = nil

        audioRuntime.cleanupAsync(deactivate: false, discardAudioFile: discardAudioFile)
    }

    private func cleanupAudioSession(deactivate: Bool, discardAudioFile: Bool) {
        recognitionRequest?.endAudio()
        recognitionRequest = nil

        recognitionTask?.cancel()
        recognitionTask = nil

        audioRuntime.cleanupAsync(deactivate: deactivate, discardAudioFile: discardAudioFile)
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
            errorMessage = L("请在手机「设置」中开启语音识别权限，就能直接说话转文字啦。", "Please enable Speech Recognition in Settings to speak instead of typing.")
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
            errorMessage = L("请在手机「设置」中开启麦克风权限，方便您用说话代替打字。", "Please enable Microphone access in Settings to speak instead of typing.")
            return false
        }

        return true
    }
}
