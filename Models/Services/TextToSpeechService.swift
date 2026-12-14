import Foundation
import AVFoundation
import Observation

/// Warm, natural Mandarin speech synthesizer tailored for elderly companionship.
/// Automatically selects the warmest high-quality Apple voice available (Siri / Premium / Enhanced / warm Mandarin)
/// and applies natural sentence-by-sentence phrasing with gentle questioning intonation.
@Observable
@MainActor
final class TextToSpeechService: NSObject, AVSpeechSynthesizerDelegate {
    static let shared = TextToSpeechService()

    var speakingID: String? = nil
    /// Whether AI responses automatically read aloud when received.
    var isAutoSpeakEnabled: Bool = true
    /// Optional user-selected voice identifier (stored in UserDefaults); nil uses automatic warmest voice ranking.
    var preferredVoiceIdentifier: String? = nil

    private let synthesizer = AVSpeechSynthesizer()
    private var pendingUtteranceCount: Int = 0
    private static let autoSpeakDefaultsKey = "pcm_auto_speak_enabled_v1"
    private static let voiceIDDefaultsKey = "pcm_preferred_voice_id_v1"

    private override init() {
        super.init()
        synthesizer.delegate = self
        if UserDefaults.standard.object(forKey: Self.autoSpeakDefaultsKey) != nil {
            isAutoSpeakEnabled = UserDefaults.standard.bool(forKey: Self.autoSpeakDefaultsKey)
        } else {
            isAutoSpeakEnabled = true
        }
        preferredVoiceIdentifier = UserDefaults.standard.string(forKey: Self.voiceIDDefaultsKey)
    }

    func setAutoSpeak(_ enabled: Bool) {
        isAutoSpeakEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: Self.autoSpeakDefaultsKey)
        if !enabled {
            stop()
        }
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

    func speak(id: String, text: String) {
        stop()
        let cleaned = text
            .replacingOccurrences(of: "《", with: "")
            .replacingOccurrences(of: "》", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }

        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers])
        try? session.setActive(true)

        let selectedVoice = resolveWarmestChineseVoice()
        let isHighQualityNeural = (selectedVoice?.quality == .premium || selectedVoice?.quality == .enhanced)
            || (selectedVoice?.identifier.lowercased().contains("siri") == true)

        // Break into natural conversational sentences so pauses & questioning intonation sound human and warm
        let sentences = splitIntoNaturalSentences(cleaned)
        guard !sentences.isEmpty else { return }

        speakingID = id
        pendingUtteranceCount = sentences.count

        for (index, sentence) in sentences.enumerated() {
            let utterance = AVSpeechUtterance(string: sentence)
            utterance.voice = selectedVoice

            let isQuestion = sentence.hasSuffix("？")
                || sentence.hasSuffix("?")
                || sentence.hasSuffix("吗")
                || sentence.hasSuffix("呀")
                || sentence.hasSuffix("呢")

            // Neural / Siri voices sound most lifelike around 0.50; standard voices sound less stiff at 0.49
            let baseRate: Float = isHighQualityNeural ? 0.50 : 0.49
            utterance.rate = isQuestion ? max(0.47, baseRate - 0.015) : baseRate

            // Subtle gentle pitch lift on warm questions avoids flat robotic cadence
            utterance.pitchMultiplier = isQuestion ? 1.06 : 1.03
            utterance.volume = 0.96
            utterance.preUtteranceDelay = index == 0 ? 0.04 : 0.08
            utterance.postUtteranceDelay = index == sentences.count - 1 ? 0.05 : 0.14

            synthesizer.speak(utterance)
        }
    }

    func stop() {
        pendingUtteranceCount = 0
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
        speakingID = nil
    }

    // MARK: - Warmest Mandarin Voice Ranking

    /// Picks the warmest, most conversational Mandarin voice installed on the device.
    /// Avoids legacy stiff compact Tingting whenever Siri, Premium, Enhanced, Lili, Yu-shu, or Meijia is available.
    private func resolveWarmestChineseVoice() -> AVSpeechSynthesisVoice? {
        if let preferred = preferredVoiceIdentifier,
           let customVoice = AVSpeechSynthesisVoice(identifier: preferred) {
            return customVoice
        }

        let allVoices = AVSpeechSynthesisVoice.speechVoices()
        let mandarinVoices = allVoices.filter { voice in
            let lang = voice.language.lowercased()
            return lang.hasPrefix("zh-cn") || lang.hasPrefix("zh-tw")
        }

        guard !mandarinVoices.isEmpty else {
            return AVSpeechSynthesisVoice(language: "zh-CN")
        }

        let scored = mandarinVoices.map { voice -> (voice: AVSpeechSynthesisVoice, score: Int) in
            var score = 0
            let id = voice.identifier.lowercased()
            let name = voice.name.lowercased()
            let lang = voice.language.lowercased()

            // Strongly prefer high-fidelity neural voices
            switch voice.quality {
            case .premium:
                score += 120
            case .enhanced:
                score += 85
            default:
                score += 10
            }

            // Siri Mandarin neural voices (e.g. Yu-shu / Siri Female) sound dramatically warmer & more conversational
            if id.contains("siri") {
                score += 70
            }

            // Prefer zh-CN standard Mandarin first, while valuing warm zh-TW Meijia over legacy stiff compact Tingting
            if lang.hasPrefix("zh-cn") {
                score += 30
            } else if lang.hasPrefix("zh-tw") {
                score += 18
            }

            // Prefer warm gentle female companion voices
            if voice.gender == .female {
                score += 20
            }

            // Favor known warm, soft Chinese voices on iOS
            if id.contains("yushu") || name.contains("雨舒") || name.contains("yu-shu") {
                score += 32
            } else if id.contains("lili") || name.contains("丽丽") {
                score += 26
            } else if id.contains("meijia") || name.contains("美佳") {
                // Meijia is noticeably gentler and warmer than legacy compact Tingting
                score += 24
            } else if id.contains("tingting") || name.contains("婷婷") {
                // Tingting Premium/Enhanced is good, but compact Tingting is notoriously stiff
                if voice.quality == .default && !id.contains("siri") {
                    score -= 22
                } else {
                    score += 14
                }
            }

            // Penalize novelty / robotic voices if present
            if id.contains("eloquence") || id.contains("novelty") {
                score -= 200
            }

            return (voice, score)
        }

        return scored.max(by: { $0.score < $1.score })?.voice
            ?? AVSpeechSynthesisVoice(language: "zh-CN")
    }

    private func splitIntoNaturalSentences(_ text: String) -> [String] {
        var result: [String] = []
        var current = ""
        let terminators: Set<Character> = ["。", "！", "？", "!", "?", "\n"]

        for ch in text {
            if ch == "\n" {
                let trimmed = current.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { result.append(trimmed) }
                current = ""
            } else {
                current.append(ch)
                if terminators.contains(ch) {
                    let trimmed = current.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty { result.append(trimmed) }
                    current = ""
                }
            }
        }
        let remainder = current.trimmingCharacters(in: .whitespacesAndNewlines)
        if !remainder.isEmpty {
            result.append(remainder)
        }
        return result
    }

    // MARK: - AVSpeechSynthesizerDelegate

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in
            if self.pendingUtteranceCount > 0 {
                self.pendingUtteranceCount -= 1
            }
            if self.pendingUtteranceCount == 0 {
                self.speakingID = nil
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
