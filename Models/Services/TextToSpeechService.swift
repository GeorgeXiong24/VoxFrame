import Foundation
import AVFoundation
import Observation

enum SpeechSpeedPreset: String, CaseIterable, Identifiable {
    case slow = "slow"
    case gentle = "gentle"
    case normal = "normal"

    var id: String { rawValue }

    @MainActor
    var title: String {
        switch self {
        case .slow: return L("慢一点", "Slower")
        case .gentle: return L("温和适中", "Gentle")
        case .normal: return L("自然语速", "Natural")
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
    let modelKind: OfflineNeuralModelKind
    let speakerID: Int

    /// Dynamically exposes only genuinely distinct bundled offline neural speakers.
    @MainActor
    static var availablePresets: [OfflineVoiceStylePreset] {
        var list: [OfflineVoiceStylePreset] = []

        if OfflineNeuralTTSEngine.isMatchaBundled {
            list.append(
                OfflineVoiceStylePreset(
                    id: "baker_warm",
                    displayName: L("标贝温柔女声", "Baker Warm Female"),
                    subtitle: L(
                        "纯正普通话女声，柔和清晰、像晚辈陪您聊家常（极速出声）",
                        "Warm offline Mandarin female voice, clear and natural"
                    ),
                    badge: L("默认推荐", "Recommended"),
                    modelKind: .matchaBaker,
                    speakerID: 0
                )
            )
        }

        if OfflineNeuralTTSEngine.isKokoroBundled {
            list.append(contentsOf: [
                OfflineVoiceStylePreset(
                    id: "kokoro_zf_001",
                    displayName: L("清柔女声 · 小晴", "Gentle Female · Qing"),
                    subtitle: L("Kokoro 多音色女声，清亮温婉、轻松亲切", "Kokoro bright and warm female voice"),
                    badge: L("女声", "Female"),
                    modelKind: .kokoroMultiLang,
                    speakerID: 3
                ),
                OfflineVoiceStylePreset(
                    id: "kokoro_zf_003",
                    displayName: L("知性女声 · 静雅", "Graceful Female · Jingya"),
                    subtitle: L("Kokoro 端庄温润女声，朗读长篇回忆日记格外有韵味", "Kokoro poised female voice ideal for long stories"),
                    badge: L("女声", "Female"),
                    modelKind: .kokoroMultiLang,
                    speakerID: 5
                ),
                OfflineVoiceStylePreset(
                    id: "kokoro_zm_009",
                    displayName: L("温暖男声 · 明朗", "Warm Male · Minglang"),
                    subtitle: L("Kokoro 温和醇厚男声，沉稳舒心、字字清楚", "Kokoro warm and steady male voice"),
                    badge: L("男声", "Male"),
                    modelKind: .kokoroMultiLang,
                    speakerID: 58
                ),
                OfflineVoiceStylePreset(
                    id: "kokoro_zm_010",
                    displayName: L("沉稳男声 · 志远", "Calm Male · Zhiyuan"),
                    subtitle: L("Kokoro 磁性质感男声，从容大气、适合朗读回忆录", "Kokoro deep, calm male voice for memoirs"),
                    badge: L("男声", "Male"),
                    modelKind: .kokoroMultiLang,
                    speakerID: 59
                )
            ])
        }

        if list.isEmpty {
            list.append(
                OfflineVoiceStylePreset(
                    id: "baker_warm",
                    displayName: L("标贝温柔女声", "Baker Warm Female"),
                    subtitle: L("纯正普通话离线神经女声", "Offline Mandarin neural female voice"),
                    badge: L("默认推荐", "Recommended"),
                    modelKind: .matchaBaker,
                    speakerID: 0
                )
            )
        }

        return list
    }

    @MainActor
    static var defaultPreset: OfflineVoiceStylePreset {
        availablePresets[0]
    }
}

/// 100% On-Device Offline Mandarin Neural Speech Service powered by Sherpa-ONNX.
/// Features chunked pipelined synthesis so even 500-character diaries begin speaking in ~0.3s
/// while subsequent sentences synthesize seamlessly in the background.
@Observable
@MainActor
final class TextToSpeechService: NSObject, AVAudioPlayerDelegate, AVSpeechSynthesizerDelegate {
    static let shared = TextToSpeechService()

    /// ID of the message/item currently playing audio.
    var speakingID: String? = nil
    /// ID of the message/item currently synthesizing the first chunk on-device.
    var loadingID: String? = nil
    /// Whether AI responses automatically read aloud when received.
    var isAutoSpeakEnabled: Bool = true
    /// Selected offline neural voice timbre preset.
    var selectedStyleID: String = OfflineVoiceStylePreset.defaultPreset.id
    /// Speaking speed preset (cleanly independent from voice timbre).
    var speedPreset: SpeechSpeedPreset = .gentle
    /// Optional switch if user explicitly wants to use Apple's built-in voice.
    var useSystemAppleVoice: Bool = false
    /// Reflects whether the on-device neural voice engine is ready.
    var isOfflineNeuralReady: Bool = OfflineNeuralTTSEngine.areModelFilesBundled

    private var activeSynthesisTask: Task<Void, Never>? = nil
    private var audioPlayer: AVAudioPlayer? = nil
    private var playbackGeneration: Int = 0
    private var chunkFinishContinuation: CheckedContinuation<Bool, Never>? = nil

    // Lightweight in-memory per-chunk WAV cache for instant 0ms replay
    private var audioCache: [String: Data] = [:]
    private var audioCacheOrder: [String] = []
    private let maxCachedClips = 48

    // Fallback Apple synthesizer (used only if user enables system voice or models aren't bundled)
    private let fallbackSynthesizer = AVSpeechSynthesizer()
    private var pendingFallbackUtterances: Int = 0

    private static let autoSpeakDefaultsKey = "pcm_auto_speak_enabled_v1"
    private static let styleIDDefaultsKey = "pcm_offline_neural_style_id_v2"
    private static let speedPresetDefaultsKey = "pcm_speech_speed_preset_v1"
    private static let useSystemAppleDefaultsKey = "pcm_use_system_apple_tts_v2"

    var currentStylePreset: OfflineVoiceStylePreset {
        OfflineVoiceStylePreset.availablePresets.first(where: { $0.id == selectedStyleID })
            ?? OfflineVoiceStylePreset.defaultPreset
    }

    var currentActiveVoiceDisplayName: String {
        if AppLanguageSettings.shared.isEnglish {
            return "Apple English Voice"
        }
        if useSystemAppleVoice || !isOfflineNeuralReady {
            return L("苹果系统语音", "Apple System Voice")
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
           OfflineVoiceStylePreset.availablePresets.contains(where: { $0.id == savedStyle }) {
            selectedStyleID = savedStyle
        } else {
            selectedStyleID = OfflineVoiceStylePreset.defaultPreset.id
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
        let sample = L(
            "您好呀，今天天气真不错，咱们一起慢慢聊聊这张照片里的故事吧！",
            "Hello there! What a lovely day to sit back and share the story behind this photo."
        )
        speak(
            id: previewID,
            text: sample,
            overridePreset: preset,
            forceOfflineNeural: !AppLanguageSettings.shared.isEnglish
        )
    }

    func speak(
        id: String,
        text: String,
        overridePreset: OfflineVoiceStylePreset? = nil,
        overrideSpeed: Float? = nil,
        overrideSilenceScale: Float? = nil,
        forceOfflineNeural: Bool = false
    ) {
        stop(deactivateSession: false)

        let cleaned = sanitizeForNaturalSpeech(text)
        guard !cleaned.isEmpty else { return }

        playbackGeneration += 1
        let currentGen = playbackGeneration

        let preset = overridePreset ?? currentStylePreset
        let isEnglishText = !cleaned.containsCJK
        // Matcha Baker is a Mandarin-only model; route English text to Apple's natural on-device English voice.
        let modelSupportsText = (preset.modelKind == .kokoroMultiLang) || !isEnglishText
        let shouldUseNeural = (forceOfflineNeural || !useSystemAppleVoice)
            && OfflineNeuralTTSEngine.areModelFilesBundled
            && modelSupportsText
            && !(AppLanguageSettings.shared.isEnglish && isEnglishText && preset.modelKind == .matchaBaker)
        guard shouldUseNeural else {
            speakWithOfflineAppleFallback(id: id, text: cleaned)
            return
        }

        let speed = overrideSpeed ?? speedPreset.neuralSpeed
        let silenceScale = overrideSilenceScale ?? speedPreset.neuralSilenceScale
        let chunks = splitIntoSpeechChunks(cleaned)
        guard !chunks.isEmpty else { return }

        // If first chunk isn't already cached, show brief loading state only until chunk 0 is ready (~0.3s)
        let firstCacheKey = makeCacheKey(preset: preset, speed: speed, silenceScale: silenceScale, chunk: chunks[0])
        if audioCache[firstCacheKey] == nil {
            loadingID = id
        }

        activeSynthesisTask = Task { [weak self] in
            guard let self else { return }
            await self.runPipelinedNeuralPlayback(
                id: id,
                chunks: chunks,
                preset: preset,
                speed: speed,
                silenceScale: silenceScale,
                generation: currentGen,
                fullFallbackText: cleaned
            )
        }
    }

    func stop(deactivateSession: Bool = true) {
        playbackGeneration += 1
        activeSynthesisTask?.cancel()
        activeSynthesisTask = nil
        loadingID = nil

        // Unblock any awaiting chunk playback cleanly
        if let continuation = chunkFinishContinuation {
            chunkFinishContinuation = nil
            continuation.resume(returning: false)
        }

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

    // MARK: - Pipelined Chunk Synthesis & Seamless Playback

    private func runPipelinedNeuralPlayback(
        id: String,
        chunks: [String],
        preset: OfflineVoiceStylePreset,
        speed: Float,
        silenceScale: Float,
        generation: Int,
        fullFallbackText: String
    ) async {
        // Synthesize chunk 0 immediately
        var currentChunkTask = startChunkSynthesisTask(
            chunk: chunks[0],
            preset: preset,
            speed: speed,
            silenceScale: silenceScale
        )

        var playedAnyChunk = false

        for index in chunks.indices {
            guard !Task.isCancelled, playbackGeneration == generation else {
                currentChunkTask.cancel()
                return
            }

            let wavData = await currentChunkTask.value

            guard !Task.isCancelled, playbackGeneration == generation else { return }

            // Pre-synthesize the NEXT chunk concurrently while the current chunk is playing!
            var nextChunkTask: Task<Data?, Never>? = nil
            if index + 1 < chunks.count {
                nextChunkTask = startChunkSynthesisTask(
                    chunk: chunks[index + 1],
                    preset: preset,
                    speed: speed,
                    silenceScale: silenceScale
                )
            }

            if index == 0 {
                loadingID = nil
            }

            if let wavData, !wavData.isEmpty {
                isOfflineNeuralReady = true
                let cacheKey = makeCacheKey(preset: preset, speed: speed, silenceScale: silenceScale, chunk: chunks[index])
                storeInCache(key: cacheKey, data: wavData)

                let finishedNormally = await playWAVChunkAndWait(wavData, id: id, generation: generation)
                playedAnyChunk = true

                if !finishedNormally || Task.isCancelled || playbackGeneration != generation {
                    nextChunkTask?.cancel()
                    return
                }
            } else if !playedAnyChunk {
                nextChunkTask?.cancel()
                speakWithOfflineAppleFallback(id: id, text: fullFallbackText)
                return
            }

            if let nextTask = nextChunkTask {
                currentChunkTask = nextTask
            }
        }

        // All chunks finished cleanly
        if playbackGeneration == generation {
            audioPlayer = nil
            speakingID = nil
            loadingID = nil
            deactivateAudioSessionAsync()
        }
    }

    private func startChunkSynthesisTask(
        chunk: String,
        preset: OfflineVoiceStylePreset,
        speed: Float,
        silenceScale: Float
    ) -> Task<Data?, Never> {
        let cacheKey = makeCacheKey(preset: preset, speed: speed, silenceScale: silenceScale, chunk: chunk)
        if let cached = audioCache[cacheKey] {
            return Task { cached }
        }
        return Task.detached(priority: .userInitiated) {
            await OfflineNeuralTTSEngine.shared.synthesizeToWAV(
                text: chunk,
                modelKind: preset.modelKind,
                speakerID: preset.speakerID,
                speed: speed,
                silenceScale: silenceScale
            )
        }
    }

    private func playWAVChunkAndWait(_ data: Data, id: String, generation: Int) async -> Bool {
        guard playbackGeneration == generation else { return false }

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

            return await withCheckedContinuation { continuation in
                // Safety: resume any dangling continuation if somehow still present
                if let existing = self.chunkFinishContinuation {
                    self.chunkFinishContinuation = nil
                    existing.resume(returning: false)
                }
                self.chunkFinishContinuation = continuation
                if !player.play() {
                    self.audioPlayer = nil
                    let cont = self.chunkFinishContinuation
                    self.chunkFinishContinuation = nil
                    cont?.resume(returning: false)
                }
            }
        } catch {
            self.audioPlayer = nil
            return false
        }
    }

    /// Splits long text (e.g. a full diary) into natural short speech chunks so the very first chunk
    /// synthesizes in ~0.3s and subsequent chunks pipeline seamlessly while audio is playing.
    private func splitIntoSpeechChunks(_ text: String) -> [String] {
        let paragraphs = text
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        let sentenceTerminators: Set<Character> = ["。", "！", "？", "；", "!", "?", ";"]
        let softBreaks: Set<Character> = ["，", "、", ",", "：", ":"]

        var rawSentences: [String] = []
        for para in paragraphs {
            var current = ""
            for ch in para {
                current.append(ch)
                if sentenceTerminators.contains(ch) {
                    let trimmed = current.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty { rawSentences.append(trimmed) }
                    current = ""
                }
            }
            let tail = current.trimmingCharacters(in: .whitespacesAndNewlines)
            if !tail.isEmpty {
                rawSentences.append(tail)
            }
        }

        // Break overly long sentences at commas, and pack short sentences into ~32-55 char chunks
        var chunks: [String] = []
        var buffer = ""

        for sentence in rawSentences {
            let maxChunkLen = chunks.isEmpty ? 34 : 58

            if sentence.count > maxChunkLen {
                if !buffer.isEmpty {
                    chunks.append(buffer)
                    buffer = ""
                }
                var sub = ""
                for ch in sentence {
                    sub.append(ch)
                    if sub.count >= (chunks.isEmpty ? 22 : 36), softBreaks.contains(ch) {
                        chunks.append(sub.trimmingCharacters(in: .whitespacesAndNewlines))
                        sub = ""
                    } else if sub.count >= maxChunkLen {
                        chunks.append(sub.trimmingCharacters(in: .whitespacesAndNewlines))
                        sub = ""
                    }
                }
                let rem = sub.trimmingCharacters(in: .whitespacesAndNewlines)
                if !rem.isEmpty {
                    buffer = rem
                }
            } else if buffer.isEmpty {
                buffer = sentence
            } else if buffer.count + sentence.count <= maxChunkLen {
                buffer += sentence
            } else {
                chunks.append(buffer)
                buffer = sentence
            }
        }

        if !buffer.isEmpty {
            chunks.append(buffer)
        }

        return chunks.filter { !$0.isEmpty }
    }

    private func makeCacheKey(
        preset: OfflineVoiceStylePreset,
        speed: Float,
        silenceScale: Float,
        chunk: String
    ) -> String {
        "\(preset.id)|\(String(format: "%.2f", speed))|\(String(format: "%.2f", silenceScale))|\(chunk)"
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

        let selectedVoice = text.containsCJK ? resolveBestAppleChineseVoice() : resolveBestAppleEnglishVoice()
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

    private func resolveBestAppleEnglishVoice() -> AVSpeechSynthesisVoice? {
        let englishVoices = AVSpeechSynthesisVoice.speechVoices().filter { voice in
            let lang = voice.language.lowercased()
            let id = voice.identifier.lowercased()
            guard lang.hasPrefix("en-us") || lang.hasPrefix("en-gb") else { return false }
            return !id.contains("eloquence") && !id.contains("novelty")
        }

        let best = englishVoices.max { lhs, rhs in
            appleEnglishVoiceScore(lhs) < appleEnglishVoiceScore(rhs)
        }
        return best ?? AVSpeechSynthesisVoice(language: "en-US")
    }

    private func appleEnglishVoiceScore(_ voice: AVSpeechSynthesisVoice) -> Int {
        var score = 0
        let id = voice.identifier.lowercased()
        switch voice.quality {
        case .premium: score += 200
        case .enhanced: score += 140
        default: score += 10
        }
        if id.contains("siri") { score += 100 }
        if voice.language.lowercased().hasPrefix("en-us") { score += 25 }
        if voice.gender == .female { score += 15 }
        if id.contains("ava") || id.contains("zoe") || id.contains("samantha") || id.contains("allison") { score += 25 }
        return score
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
        let waveReplacement = text.containsCJK ? "。" : "."
        return text
            .replacingOccurrences(of: "《", with: "")
            .replacingOccurrences(of: "》", with: "")
            .replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "「", with: "")
            .replacingOccurrences(of: "」", with: "")
            .replacingOccurrences(of: "~", with: waveReplacement)
            .replacingOccurrences(of: "～", with: waveReplacement)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - AVAudioPlayerDelegate

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            if self.audioPlayer === player {
                self.audioPlayer = nil
                if let cont = self.chunkFinishContinuation {
                    self.chunkFinishContinuation = nil
                    cont.resume(returning: flag)
                } else {
                    self.speakingID = nil
                    self.deactivateAudioSessionAsync()
                }
            }
        }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        Task { @MainActor in
            if self.audioPlayer === player {
                self.audioPlayer = nil
                if let cont = self.chunkFinishContinuation {
                    self.chunkFinishContinuation = nil
                    cont.resume(returning: false)
                } else {
                    self.speakingID = nil
                    self.deactivateAudioSessionAsync()
                }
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
