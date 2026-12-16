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

    var rate: Float {
        switch self {
        case .slow: return 0.44
        case .gentle: return 0.48
        case .normal: return 0.51
        }
    }
}

struct VoiceOption: Identifiable, Equatable {
    let id: String
    let rawName: String
    let displayName: String
    let subtitle: String
    let qualityBadge: String
    let isHighQuality: Bool
    let score: Int
}

/// Warm, natural Mandarin speech synthesizer tailored for elderly companionship.
/// Keeps pitch unmodified (1.0) so Mandarin tones stay authentic and free of robotic artifacts,
/// speaks in coherent natural paragraphs so Apple's prosody engine handles rhythm smoothly,
/// and supports browsing/previewing installed Enhanced, Premium, and Siri Mandarin voices.
@Observable
@MainActor
final class TextToSpeechService: NSObject, AVSpeechSynthesizerDelegate {
    static let shared = TextToSpeechService()

    var speakingID: String? = nil
    /// Whether AI responses automatically read aloud when received.
    var isAutoSpeakEnabled: Bool = true
    /// Optional user-selected voice identifier (stored in UserDefaults); nil uses automatic warmest voice ranking.
    var preferredVoiceIdentifier: String? = nil
    /// Elderly-friendly speech pace preset.
    var speedPreset: SpeechSpeedPreset = .gentle

    private let synthesizer = AVSpeechSynthesizer()
    private var pendingUtteranceCount: Int = 0
    private static let autoSpeakDefaultsKey = "pcm_auto_speak_enabled_v1"
    private static let voiceIDDefaultsKey = "pcm_preferred_voice_id_v1"
    private static let speedPresetDefaultsKey = "pcm_speech_speed_preset_v1"

    private override init() {
        super.init()
        synthesizer.delegate = self
        if UserDefaults.standard.object(forKey: Self.autoSpeakDefaultsKey) != nil {
            isAutoSpeakEnabled = UserDefaults.standard.bool(forKey: Self.autoSpeakDefaultsKey)
        } else {
            isAutoSpeakEnabled = true
        }
        preferredVoiceIdentifier = UserDefaults.standard.string(forKey: Self.voiceIDDefaultsKey)
        if let savedSpeed = UserDefaults.standard.string(forKey: Self.speedPresetDefaultsKey),
           let preset = SpeechSpeedPreset(rawValue: savedSpeed) {
            speedPreset = preset
        }
    }

    func setAutoSpeak(_ enabled: Bool) {
        isAutoSpeakEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: Self.autoSpeakDefaultsKey)
        if !enabled {
            stop()
        }
    }

    func setPreferredVoice(_ identifier: String?) {
        preferredVoiceIdentifier = identifier
        if let identifier {
            UserDefaults.standard.set(identifier, forKey: Self.voiceIDDefaultsKey)
        } else {
            UserDefaults.standard.removeObject(forKey: Self.voiceIDDefaultsKey)
        }
    }

    func setSpeedPreset(_ preset: SpeechSpeedPreset) {
        speedPreset = preset
        UserDefaults.standard.set(preset.rawValue, forKey: Self.speedPresetDefaultsKey)
    }

    /// Speaks an AI reply automatically if auto-speak is enabled.
    func autoSpeakIfEnabled(id: String, text: String) {
        guard isAutoSpeakEnabled else { return }
        speak(id: id, text: text)
    }

    func toggleSpeak(id: String, text: String) {
        if speakingID == id, synthesizer.isSpeaking {
            stop()
            return
        }
        speak(id: id, text: text)
    }

    /// Previews a specific voice identifier (or automatic best voice if nil) with a warm conversational sample.
    func previewVoice(identifier: String?) {
        let sample = "您好呀，今天天气真不错，咱们一起慢慢聊聊这张照片里的故事吧！"
        let previewVoice = identifier.flatMap { AVSpeechSynthesisVoice(identifier: $0) } ?? resolveWarmestChineseVoice()
        speak(id: "voice_preview_\(identifier ?? "auto")", text: sample, overrideVoice: previewVoice)
    }

    func speak(id: String, text: String, overrideVoice: AVSpeechSynthesisVoice? = nil) {
        stop(deactivateSession: false)

        let cleaned = sanitizeForNaturalSpeech(text)
        guard !cleaned.isEmpty else { return }

        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? session.setActive(true)

        let selectedVoice = overrideVoice ?? resolveWarmestChineseVoice()

        // Split ONLY by natural paragraph breaks so iOS's prosody model flows naturally across commas,
        // periods, and questions without artificial choppy stops or unnatural pitch jumps.
        let paragraphs = cleaned
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !paragraphs.isEmpty else { return }

        speakingID = id
        pendingUtteranceCount = paragraphs.count

        for (index, paragraph) in paragraphs.enumerated() {
            let utterance = AVSpeechUtterance(string: paragraph)
            utterance.voice = selectedVoice
            utterance.rate = speedPreset.rate
            // Always keep pitchMultiplier at 1.0 for Mandarin Chinese: altering pitch warps Chinese tones
            // and creates a robotic/metallic vocoder sheen.
            utterance.pitchMultiplier = 1.0
            utterance.volume = 0.98
            utterance.preUtteranceDelay = index == 0 ? 0.02 : 0.12
            utterance.postUtteranceDelay = 0.06

            synthesizer.speak(utterance)
        }
    }

    func stop(deactivateSession: Bool = true) {
        pendingUtteranceCount = 0
        if synthesizer.isSpeaking || synthesizer.isPaused {
            synthesizer.stopSpeaking(at: .immediate)
        }
        speakingID = nil
        if deactivateSession {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    // MARK: - Voice Discovery & Ranking

    var currentActiveVoiceDisplayName: String {
        if let voice = resolveWarmestChineseVoice() {
            return makeVoiceOption(from: voice).displayName
        }
        return "系统默认中文"
    }

    /// Returns whether at least one Enhanced, Premium, or Siri neural Mandarin voice is installed on this device.
    var hasHighQualityVoiceInstalled: Bool {
        availableMandarinVoices().contains { $0.isHighQuality }
    }

    /// Returns all usable Mandarin Chinese voices installed on the device, sorted from warmest/highest-quality first.
    func availableMandarinVoices() -> [VoiceOption] {
        let allVoices = AVSpeechSynthesisVoice.speechVoices()
        let mandarinVoices = allVoices.filter { voice in
            let lang = voice.language.lowercased()
            let id = voice.identifier.lowercased()
            guard lang.hasPrefix("zh-cn") || lang.hasPrefix("zh-tw") else { return false }
            // Exclude novelty / retro Eloquence robotic voices
            if id.contains("eloquence") || id.contains("novelty") || id.contains("synthesis.voice") {
                return false
            }
            return true
        }

        return mandarinVoices
            .map { makeVoiceOption(from: $0) }
            .sorted { lhs, rhs in
                if lhs.score != rhs.score {
                    return lhs.score > rhs.score
                }
                return lhs.displayName < rhs.displayName
            }
    }

    private func resolveWarmestChineseVoice() -> AVSpeechSynthesisVoice? {
        if let preferred = preferredVoiceIdentifier,
           let customVoice = AVSpeechSynthesisVoice(identifier: preferred) {
            return customVoice
        }

        let ranked = availableMandarinVoices()
        if let best = ranked.first, let voice = AVSpeechSynthesisVoice(identifier: best.id) {
            return voice
        }

        return AVSpeechSynthesisVoice(language: "zh-CN")
    }

    private func makeVoiceOption(from voice: AVSpeechSynthesisVoice) -> VoiceOption {
        let id = voice.identifier.lowercased()
        let nameLower = voice.name.lowercased()
        let lang = voice.language.lowercased()
        let isSiri = id.contains("siri")
        let isHighQuality = (voice.quality == .premium || voice.quality == .enhanced || isSiri)

        var score = 0
        switch voice.quality {
        case .premium: score += 200
        case .enhanced: score += 140
        default: score += 10
        }

        if isSiri { score += 100 }
        if lang.hasPrefix("zh-cn") { score += 28 }
        else if lang.hasPrefix("zh-tw") { score += 20 }

        if voice.gender == .female { score += 18 }

        // Known warm, gentle Mandarin voices on iOS
        if id.contains("yushu") || nameLower.contains("雨舒") || nameLower.contains("yu-shu") {
            score += 36
        } else if id.contains("lili") || nameLower.contains("丽丽") {
            score += 34
        } else if id.contains("shanshan") || nameLower.contains("珊珊") || id.contains("siqi") || nameLower.contains("思琪") {
            score += 30
        } else if id.contains("meijia") || nameLower.contains("美佳") {
            // Meijia is noticeably softer and warmer than legacy compact Tingting
            score += 26
        } else if id.contains("tingting") || nameLower.contains("婷婷") {
            if isHighQuality {
                score += 22
            } else {
                // Legacy compact Tingting sounds stiffest; prefer Meijia or any Enhanced voice over it
                score -= 24
            }
        }

        let regionLabel = lang.hasPrefix("zh-tw") ? "柔和国语" : "普通话"
        let qualityBadge: String
        let subtitle: String

        if voice.quality == .premium {
            qualityBadge = "超清真人"
            subtitle = "自然温暖 · \(regionLabel)"
        } else if isSiri {
            qualityBadge = "自然神经"
            subtitle = "亲切对话感 · \(regionLabel)"
        } else if voice.quality == .enhanced {
            qualityBadge = "优化自然"
            subtitle = "清晰柔和 · \(regionLabel)"
        } else {
            qualityBadge = "基础音色"
            subtitle = "系统预装 · \(regionLabel)"
        }

        let cleanName = friendlyChineseName(for: voice)
        return VoiceOption(
            id: voice.identifier,
            rawName: voice.name,
            displayName: cleanName,
            subtitle: subtitle,
            qualityBadge: qualityBadge,
            isHighQuality: isHighQuality,
            score: score
        )
    }

    private func friendlyChineseName(for voice: AVSpeechSynthesisVoice) -> String {
        let lower = (voice.identifier + " " + voice.name).lowercased()
        let base: String
        if lower.contains("yushu") || lower.contains("yu-shu") || lower.contains("雨舒") {
            base = "雨舒"
        } else if lower.contains("lili") || lower.contains("丽丽") {
            base = "丽丽"
        } else if lower.contains("meijia") || lower.contains("美佳") {
            base = "美佳"
        } else if lower.contains("tingting") || lower.contains("婷婷") {
            base = "婷婷"
        } else if lower.contains("shanshan") || lower.contains("珊珊") {
            base = "珊珊"
        } else if lower.contains("siqi") || lower.contains("思琪") {
            base = "思琪"
        } else if lower.contains("limu") || lower.contains("li-mu") || lower.contains("立木") {
            base = "立木"
        } else if lower.contains("binbin") || lower.contains("彬彬") {
            base = "彬彬"
        } else if lower.contains("siri") {
            base = voice.gender == .male ? "自然男声（Siri）" : "温和女声（Siri）"
        } else {
            base = voice.name
        }

        switch voice.quality {
        case .premium: return "\(base)（超清）"
        case .enhanced: return "\(base)（优化）"
        default: return base
        }
    }

    private func sanitizeForNaturalSpeech(_ text: String) -> String {
        return text
            .replacingOccurrences(of: "《", with: "")
            .replacingOccurrences(of: "》", with: "")
            .replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "「", with: "")
            .replacingOccurrences(of: "」", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - AVSpeechSynthesizerDelegate

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in
            if self.pendingUtteranceCount > 0 {
                self.pendingUtteranceCount -= 1
            }
            if self.pendingUtteranceCount == 0 {
                self.speakingID = nil
                try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            }
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in
            self.pendingUtteranceCount = 0
            self.speakingID = nil
        }
    }
}
