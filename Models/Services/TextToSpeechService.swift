import Foundation
import AVFoundation
import Observation

enum SpeechSpeedPreset: String, CaseIterable, Identifiable {
    case slow = "slow"
    case gentle = "gentle"
    case normal = "normal"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .slow: return "慢一点"
        case .gentle: return "温和适中"
        case .normal: return "自然语速"
        }
    }

    var neuralSpeed: Float {
        switch self {
        case .slow: return 0.84
        case .gentle: return 0.94
        case .normal: return 1.04
        }
    }

    var neuralSilenceScale: Float {
        switch self {
        case .slow: return 0.28
        case .gentle: return 0.22
        case .normal: return 0.17
        }
    }

    var appleFallbackRate: Float {
        switch self {
        case .slow: return 0.44
        case .gentle: return 0.48
        case .normal: return 0.51
        }
    }
}

struct OfflineVoiceStylePreset: Identifiable, Equatable {
    let id: String
    let displayName: String
    let subtitle: String
    let badge: String
    let speedMultiplier: Float
    let silenceScale: Float

    static let presets: [OfflineVoiceStylePreset] = [
        OfflineVoiceStylePreset(
            id: "baker_warm",
            displayName: "暖心温柔女声",
            subtitle: "柔和从容、字字清晰，像贴心晚辈慢慢陪您聊家常",
            badge: "最推荐",
            speedMultiplier: 0.94,
            silenceScale: 0.24
        ),
        OfflineVoiceStylePreset(
            id: "baker_slow_clear",
            displayName: "清晰慢读女声",
            subtitle: "语速更舒缓、停顿更从容，长辈听起来毫不费力",
            badge: "更清楚",
            speedMultiplier: 0.84,
            silenceScale: 0.30
        ),
        OfflineVoiceStylePreset(
            id: "baker_lively",
            displayName: "亲切轻快女声",
            subtitle: "自然生动、节奏明快，适合轻松欢快地聊老照片",
            badge: "更活泼",
            speedMultiplier: 1.04,
            silenceScale: 0.18
        )
    ]

    static var defaultPreset: OfflineVoiceStylePreset {
        presets[0]
    }
}

/// 100% On-Device Offline Mandarin Neural Speech Service powered by Sherpa-ONNX Matcha-TTS (Data Baker zh).
/// Runs completely locally on iPhone with ZERO internet requests, ZERO API keys, ~0.2-0.4s latency,
/// in-memory WAV caching for instant replay, and graceful Apple system fallback only if models are absent.
@Observable
@MainActor
final class TextToSpeechService: NSObject, AVAudioPlayerDelegate, AVSpeechSynthesizerDelegate {
    static let shared = TextToSpeechService()

    /// ID of the message/item currently playing audio.
    var speakingID: String? = nil
    /// ID of the message/item currently synthesizing audio on-device.
    var loadingID: String? = nil
    /// Whether AI responses automatically read aloud when received.
    var isAutoSpeakEnabled: Bool = true
    /// Selected offline neural voice style preset.
    var selectedStyleID: String = OfflineVoiceStylePreset.defaultPreset.id
    /// Fine-grained speed adjustment preset.
    var speedPreset: SpeechSpeedPreset = .gentle
    /// Optional switch if user explicitly wants to use Apple's built-in voice.
    var useSystemAppleVoice: Bool = false
    /// Reflects whether the on-device neural voice engine is ready.
    var isOfflineNeuralReady: Bool = OfflineNeuralTTSEngine.areModelFilesBundled

    private var activeSynthesisTask: Task<Void, Never>? = nil
    private var audioPlayer: AVAudioPlayer? = nil
    private var playbackGeneration: Int = 0

    // Lightweight in-memory WAV cache for instant 0ms replay
    private var audioCache: [String: Data] = [:]
    private var audioCacheOrder: [String] = []
    private let maxCachedClips = 24

    // Fallback Apple synthesizer (used only if user enables system voice or models aren't bundled)
    private let fallbackSynthesizer = AVSpeechSynthesizer()
    private var pendingFallbackUtterances: Int = 0

    private static let autoSpeakDefaultsKey = "pcm_auto_speak_enabled_v1"
    private static let styleIDDefaultsKey = "pcm_offline_neural_style_id_v1"
    private static let speedPresetDefaultsKey = "pcm_speech_speed_preset_v1"
    private static let useSystemAppleDefaultsKey = "pcm_use_system_apple_tts_v2"

    var currentStylePreset: OfflineVoiceStylePreset {
        OfflineVoiceStylePreset.presets.first(where: { $0.id == selectedStyleID })
            ?? OfflineVoiceStylePreset.defaultPreset
    }

    var currentActiveVoiceDisplayName: String {
        if useSystemAppleVoice || !isOfflineNeuralReady {
            return "苹果系统语音"
        }
        return currentStylePreset.displayName
    }

    private override init() {
        super.init()
        fallbackSynthesizer.delegate = self

        if UserDefaults.standard.object(forKey: Self.autoSpeakDefaultsKey) != nil {
            isAutoSpeakEnabled = UserDefaults.standard.bool(forKey: Self.autoSpeakDefaultsKey)
        } else {
            isAutoSpeakEnabled = true
        }

        if let savedStyle = UserDefaults.standard.string(forKey: Self.styleIDDefaultsKey),
           OfflineVoiceStylePreset.presets.contains(where: { $0.id == savedStyle }) {
            selectedStyleID = savedStyle
        }

        if let savedSpeed = UserDefaults.standard.string(forKey: Self.speedPresetDefaultsKey),
           let preset = SpeechSpeedPreset(rawValue: savedSpeed) {
            speedPreset = preset
        }

        useSystemAppleVoice = UserDefaults.standard.bool(forKey: Self.useSystemAppleDefaultsKey)
    }

    /// Warms up the on-device neural TTS weights asynchronously at app launch so first playback is instant.
    func warmUpOfflineEngine() {
        Task.detached(priority: .utility) {
            let ready = await OfflineNeuralTTSEngine.shared.isEngineReady()
            await MainActor.run {
                TextToSpeechService.shared.isOfflineNeuralReady = ready
            }
        }
    }

    // MARK: - Settings Mutators

    func setAutoSpeak(_ enabled: Bool) {
        isAutoSpeakEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: Self.autoSpeakDefaultsKey)
        if !enabled {
            stop()
        }
    }

    func setSelectedStyle(_ styleID: String) {
        selectedStyleID = styleID
        useSystemAppleVoice = false
        UserDefaults.standard.set(styleID, forKey: Self.styleIDDefaultsKey)
        UserDefaults.standard.set(false, forKey: Self.useSystemAppleDefaultsKey)

        // Keep speedPreset aligned with the style preset for intuitive UX
        switch styleID {
        case "baker_slow_clear": setSpeedPreset(.slow)
        case "baker_lively": setSpeedPreset(.normal)
        default: setSpeedPreset(.gentle)
        }
    }

    func setSpeedPreset(_ preset: SpeechSpeedPreset) {
        speedPreset = preset
        UserDefaults.standard.set(preset.rawValue, forKey: Self.speedPresetDefaultsKey)
    }

    func setUseSystemAppleVoice(_ useApple: Bool) {
        useSystemAppleVoice = useApple
        UserDefaults.standard.set(useApple, forKey: Self.useSystemAppleDefaultsKey)
    }

    // MARK: - Public Playback API

    /// Speaks an AI reply automatically if auto-speak is enabled.
    func autoSpeakIfEnabled(id: String, text: String) {
        guard isAutoSpeakEnabled else { return }
        speak(id: id, text: text)
    }

    func toggleSpeak(id: String, text: String) {
        if speakingID == id || loadingID == id {
            stop()
            return
        }
        speak(id: id, text: text)
    }

    func previewStyle(_ preset: OfflineVoiceStylePreset) {
        let previewID = "voice_preview_\(preset.id)"
        if speakingID == previewID || loadingID == previewID {
            stop()
            return
        }
        let sample = "您好呀，今天天气真不错，咱们一起慢慢聊聊这张照片里的故事吧！"
        speak(
            id: previewID,
            text: sample,
            overrideSpeed: preset.speedMultiplier,
            overrideSilenceScale: preset.silenceScale,
            forceOfflineNeural: true
        )
    }

    func speak(
        id: String,
        text: String,
        overrideSpeed: Float? = nil,
        overrideSilenceScale: Float? = nil,
        forceOfflineNeural: Bool = false
    ) {
        stop(deactivateSession: false)

        let cleaned = sanitizeForNaturalSpeech(text)
        guard !cleaned.isEmpty else { return }

        playbackGeneration += 1
        let currentGen = playbackGeneration

        let shouldUseNeural = (forceOfflineNeural || !useSystemAppleVoice) && OfflineNeuralTTSEngine.areModelFilesBundled
        guard shouldUseNeural else {
            speakWithOfflineAppleFallback(id: id, text: cleaned)
            return
        }

        let speed = overrideSpeed ?? speedPreset.neuralSpeed
        let silenceScale = overrideSilenceScale ?? speedPreset.neuralSilenceScale
        let cacheKey = "\(String(format: "%.2f", speed))|\(String(format: "%.2f", silenceScale))|\(cleaned)"

        if let cachedWAV = audioCache[cacheKey] {
            playWAVData(cachedWAV, id: id, generation: currentGen, fallbackText: cleaned)
            return
        }

        loadingID = id
        activeSynthesisTask = Task { [weak self] in
            guard let self else { return }
            let wavData = await Task.detached(priority: .userInitiated) {
                await OfflineNeuralTTSEngine.shared.synthesizeToWAV(
                    text: cleaned,
                    speed: speed,
                    silenceScale: silenceScale
                )
            }.value

            guard !Task.isCancelled, self.playbackGeneration == currentGen else { return }
            self.loadingID = nil

            if let wavData, !wavData.isEmpty {
                self.isOfflineNeuralReady = true
                self.storeInCache(key: cacheKey, data: wavData)
                self.playWAVData(wavData, id: id, generation: currentGen, fallbackText: cleaned)
            } else {
                self.speakWithOfflineAppleFallback(id: id, text: cleaned)
            }
        }
    }

    func stop(deactivateSession: Bool = true) {
        playbackGeneration += 1
        activeSynthesisTask?.cancel()
        activeSynthesisTask = nil
        loadingID = nil

        if let player = audioPlayer {
            player.delegate = nil
            if player.isPlaying {
                player.stop()
            }
            audioPlayer = nil
        }

        pendingFallbackUtterances = 0
        if fallbackSynthesizer.isSpeaking || fallbackSynthesizer.isPaused {
            fallbackSynthesizer.stopSpeaking(at: .immediate)
        }

        speakingID = nil

        if deactivateSession {
            deactivateAudioSessionAsync()
        }
    }

    // MARK: - Playback & Cache Helpers

    private func playWAVData(_ data: Data, id: String, generation: Int, fallbackText: String) {
        guard playbackGeneration == generation else { return }

        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? session.setActive(true)

        do {
            let player = try AVAudioPlayer(data: data, fileTypeHint: AVFileType.wav.rawValue)
            player.delegate = self
            player.volume = 1.0
            player.prepareToPlay()
            self.audioPlayer = player
            self.speakingID = id
            if !player.play() {
                self.audioPlayer = nil
                self.speakingID = nil
                speakWithOfflineAppleFallback(id: id, text: fallbackText)
            }
        } catch {
            self.audioPlayer = nil
            self.speakingID = nil
            speakWithOfflineAppleFallback(id: id, text: fallbackText)
        }
    }

    private func storeInCache(key: String, data: Data) {
        if audioCache[key] == nil {
            audioCacheOrder.append(key)
        }
        audioCache[key] = data
        while audioCacheOrder.count > maxCachedClips {
            let oldest = audioCacheOrder.removeFirst()
            audioCache.removeValue(forKey: oldest)
        }
    }

    private func deactivateAudioSessionAsync() {
        DispatchQueue.global(qos: .utility).async {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    // MARK: - Apple System Fallback

    private func speakWithOfflineAppleFallback(id: String, text: String) {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? session.setActive(true)

        let selectedVoice = resolveBestAppleChineseVoice()
        let paragraphs = text
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !paragraphs.isEmpty else { return }

        speakingID = id
        pendingFallbackUtterances = paragraphs.count

        for (index, paragraph) in paragraphs.enumerated() {
            let utterance = AVSpeechUtterance(string: paragraph)
            utterance.voice = selectedVoice
            utterance.rate = speedPreset.appleFallbackRate
            utterance.pitchMultiplier = 1.0
            utterance.volume = 0.98
            utterance.preUtteranceDelay = index == 0 ? 0.02 : 0.12
            utterance.postUtteranceDelay = 0.06
            fallbackSynthesizer.speak(utterance)
        }
    }

    private func resolveBestAppleChineseVoice() -> AVSpeechSynthesisVoice? {
        let mandarinVoices = AVSpeechSynthesisVoice.speechVoices().filter { voice in
            let lang = voice.language.lowercased()
            let id = voice.identifier.lowercased()
            guard lang.hasPrefix("zh-cn") || lang.hasPrefix("zh-tw") else { return false }
            return !id.contains("eloquence") && !id.contains("novelty")
        }

        let best = mandarinVoices.max { lhs, rhs in
            appleVoiceScore(lhs) < appleVoiceScore(rhs)
        }
        return best ?? AVSpeechSynthesisVoice(language: "zh-CN")
    }

    private func appleVoiceScore(_ voice: AVSpeechSynthesisVoice) -> Int {
        var score = 0
        let id = voice.identifier.lowercased()
        switch voice.quality {
        case .premium: score += 200
        case .enhanced: score += 140
        default: score += 10
        }
        if id.contains("siri") { score += 100 }
        if voice.language.lowercased().hasPrefix("zh-cn") { score += 25 }
        if voice.gender == .female { score += 15 }
        if id.contains("yushu") || id.contains("lili") || id.contains("meijia") { score += 25 }
        return score
    }

    private func sanitizeForNaturalSpeech(_ text: String) -> String {
        return text
            .replacingOccurrences(of: "《", with: "")
            .replacingOccurrences(of: "》", with: "")
            .replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "「", with: "")
            .replacingOccurrences(of: "」", with: "")
            .replacingOccurrences(of: "~", with: "。")
            .replacingOccurrences(of: "～", with: "。")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - AVAudioPlayerDelegate

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            if self.audioPlayer === player {
                self.audioPlayer = nil
                self.speakingID = nil
                self.deactivateAudioSessionAsync()
            }
        }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        Task { @MainActor in
            if self.audioPlayer === player {
                self.audioPlayer = nil
                self.speakingID = nil
                self.deactivateAudioSessionAsync()
            }
        }
    }

    // MARK: - AVSpeechSynthesizerDelegate

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in
            if self.pendingFallbackUtterances > 0 {
                self.pendingFallbackUtterances -= 1
            }
            if self.pendingFallbackUtterances == 0 {
                self.speakingID = nil
                self.deactivateAudioSessionAsync()
            }
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in
            self.pendingFallbackUtterances = 0
            if self.audioPlayer == nil {
                self.speakingID = nil
            }
        }
    }
}
