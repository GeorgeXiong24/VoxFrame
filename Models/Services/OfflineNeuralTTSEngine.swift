import Foundation
import SherpaOnnx

/// Identifies which bundled offline neural TTS model backend a voice preset uses.
enum OfflineNeuralModelKind: String, Codable, Equatable {
    case matchaBaker = "matcha_baker"
    case kokoroMultiLang = "kokoro_v1_1"
}

/// On-device offline Mandarin neural TTS engine powered by Sherpa-ONNX.
/// Supports:
/// 1. Matcha-TTS (Data Baker zh) + Vocos 22kHz (single warm female speaker, fast & lightweight)
/// 2. Kokoro v1.1 int8 Multi-Lang (optional plug-in in `TTSModels/kokoro-int8-multi-lang-v1_1/` with 100 distinct Chinese female & male voices)
actor OfflineNeuralTTSEngine {
    static let shared = OfflineNeuralTTSEngine()

    private var matchaWrapper: SherpaOnnxOfflineTtsWrapper?
    private var didAttemptMatchaLoad: Bool = false
    private var lastMatchaError: String? = nil

    private var kokoroWrapper: SherpaOnnxOfflineTtsWrapper?
    private var didAttemptKokoroLoad: Bool = false
    private var lastKokoroError: String? = nil

    // MARK: - Bundle Inspection

    nonisolated static var isMatchaBundled: Bool {
        resolvedMatchaPaths() != nil
    }

    nonisolated static var isKokoroBundled: Bool {
        resolvedKokoroPaths() != nil
    }

    nonisolated static var areModelFilesBundled: Bool {
        isMatchaBundled || isKokoroBundled
    }

    struct MatchaPaths {
        let acousticModel: String
        let vocoder: String
        let lexicon: String
        let tokens: String
        let ruleFsts: String
        let dictDir: String
    }

    struct KokoroPaths {
        let model: String
        let voices: String
        let tokens: String
        let lexicon: String
        let ruleFsts: String
        let dictDir: String
    }

    nonisolated static func resolvedMatchaPaths() -> MatchaPaths? {
        guard let resourceRoot = Bundle.main.resourcePath else { return nil }
        let fm = FileManager.default
        let modelsRoot = (resourceRoot as NSString).appendingPathComponent("TTSModels")
        let bakerDir = (modelsRoot as NSString).appendingPathComponent("matcha-icefall-zh-baker")

        let candidateAcousticNames = [
            "model-steps-3.onnx",
            "model-steps-6.onnx",
            "model.onnx"
        ]
        guard let acousticName = candidateAcousticNames.first(where: {
            fm.fileExists(atPath: (bakerDir as NSString).appendingPathComponent($0))
        }) else {
            return nil
        }

        let acousticPath = (bakerDir as NSString).appendingPathComponent(acousticName)
        let vocoderPath = (modelsRoot as NSString).appendingPathComponent("vocos-22khz-univ.onnx")
        let lexiconPath = (bakerDir as NSString).appendingPathComponent("lexicon.txt")
        let tokensPath = (bakerDir as NSString).appendingPathComponent("tokens.txt")

        guard fm.fileExists(atPath: vocoderPath),
              fm.fileExists(atPath: lexiconPath),
              fm.fileExists(atPath: tokensPath) else {
            return nil
        }

        let candidateFsts = ["phone.fst", "date.fst", "number.fst"]
            .map { (bakerDir as NSString).appendingPathComponent($0) }
            .filter { fm.fileExists(atPath: $0) }
        let ruleFsts = candidateFsts.joined(separator: ",")

        let candidateDict = (bakerDir as NSString).appendingPathComponent("dict")
        let dictDir = fm.fileExists(atPath: candidateDict) ? candidateDict : ""

        return MatchaPaths(
            acousticModel: acousticPath,
            vocoder: vocoderPath,
            lexicon: lexiconPath,
            tokens: tokensPath,
            ruleFsts: ruleFsts,
            dictDir: dictDir
        )
    }

    nonisolated static func resolvedKokoroPaths() -> KokoroPaths? {
        guard let resourceRoot = Bundle.main.resourcePath else { return nil }
        let fm = FileManager.default
        let modelsRoot = (resourceRoot as NSString).appendingPathComponent("TTSModels")
        let kokoroDir = (modelsRoot as NSString).appendingPathComponent("kokoro-int8-multi-lang-v1_1")

        let candidateModelNames = ["model.int8.onnx", "model.onnx"]
        guard let modelName = candidateModelNames.first(where: {
            fm.fileExists(atPath: (kokoroDir as NSString).appendingPathComponent($0))
        }) else {
            return nil
        }

        let modelPath = (kokoroDir as NSString).appendingPathComponent(modelName)
        let voicesPath = (kokoroDir as NSString).appendingPathComponent("voices.bin")
        let tokensPath = (kokoroDir as NSString).appendingPathComponent("tokens.txt")

        guard fm.fileExists(atPath: voicesPath),
              fm.fileExists(atPath: tokensPath) else {
            return nil
        }

        let lexiconFiles = ["lexicon-us-en.txt", "lexicon-zh.txt"]
            .map { (kokoroDir as NSString).appendingPathComponent($0) }
            .filter { fm.fileExists(atPath: $0) }
        guard !lexiconFiles.isEmpty else { return nil }

        let candidateFsts = ["phone-zh.fst", "date-zh.fst", "number-zh.fst"]
            .map { (kokoroDir as NSString).appendingPathComponent($0) }
            .filter { fm.fileExists(atPath: $0) }

        let candidateDict = (kokoroDir as NSString).appendingPathComponent("dict")
        let dictDir = fm.fileExists(atPath: candidateDict) ? candidateDict : ""

        return KokoroPaths(
            model: modelPath,
            voices: voicesPath,
            tokens: tokensPath,
            lexicon: lexiconFiles.joined(separator: ","),
            ruleFsts: candidateFsts.joined(separator: ","),
            dictDir: dictDir
        )
    }

    // MARK: - Lifecycle

    func warmUp() {
        if Self.isMatchaBundled {
            _ = ensureMatchaLoaded()
        } else if Self.isKokoroBundled {
            _ = ensureKokoroLoaded()
        }
    }

    func isEngineReady() -> Bool {
        if Self.isMatchaBundled && ensureMatchaLoaded() != nil {
            return true
        }
        if Self.isKokoroBundled && ensureKokoroLoaded() != nil {
            return true
        }
        return false
    }

    /// Synthesizes a single short chunk of Mandarin text into an in-memory 16-bit PCM WAV buffer off the main thread.
    func synthesizeToWAV(
        text: String,
        modelKind: OfflineNeuralModelKind = .matchaBaker,
        speakerID: Int = 0,
        speed: Float,
        silenceScale: Float
    ) -> Data? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let wrapper: SherpaOnnxOfflineTtsWrapper?
        switch modelKind {
        case .matchaBaker:
            wrapper = ensureMatchaLoaded() ?? ensureKokoroLoaded()
        case .kokoroMultiLang:
            wrapper = ensureKokoroLoaded() ?? ensureMatchaLoaded()
        }
        guard let wrapper else { return nil }

        var genConfig = SherpaOnnxGenerationConfigSwift()
        genConfig.sid = modelKind == .kokoroMultiLang ? max(0, speakerID) : 0
        genConfig.speed = max(0.65, min(1.35, speed))
        genConfig.silenceScale = max(0.10, min(0.50, silenceScale))

        let audio = wrapper.generateWithConfig(
            text: trimmed,
            config: genConfig,
            callback: nil,
            arg: nil
        )
        let samples = audio.samples
        let sampleRate = Int(audio.sampleRate)
        guard !samples.isEmpty, sampleRate > 0 else { return nil }

        return Self.encodeWAVData(samples: samples, sampleRate: sampleRate)
    }

    // MARK: - Private Loading

    private func ensureMatchaLoaded() -> SherpaOnnxOfflineTtsWrapper? {
        if let existing = matchaWrapper {
            return existing
        }
        if didAttemptMatchaLoad {
            return nil
        }
        didAttemptMatchaLoad = true

        guard let paths = Self.resolvedMatchaPaths() else {
            lastMatchaError = LBg("未找到 Matcha 离线语音模型文件", "Matcha offline TTS model files not found")
            return nil
        }

        let matchaConfig = sherpaOnnxOfflineTtsMatchaModelConfig(
            acousticModel: paths.acousticModel,
            vocoder: paths.vocoder,
            lexicon: paths.lexicon,
            tokens: paths.tokens,
            dataDir: "",
            noiseScale: 0.667,
            lengthScale: 1.0,
            dictDir: paths.dictDir
        )

        let modelConfig = sherpaOnnxOfflineTtsModelConfig(
            matcha: matchaConfig,
            numThreads: 2,
            debug: 0,
            provider: "cpu"
        )

        var ttsConfig = sherpaOnnxOfflineTtsConfig(
            model: modelConfig,
            ruleFsts: paths.ruleFsts,
            maxNumSentences: 1
        )

        let wrapper = SherpaOnnxOfflineTtsWrapper(config: &ttsConfig)
        guard wrapper.tts != nil else {
            lastMatchaError = LBg("Matcha 离线语音模型初始化失败", "Failed to initialize Matcha offline TTS model")
            return nil
        }

        self.matchaWrapper = wrapper
        self.lastMatchaError = nil
        return wrapper
    }

    private func ensureKokoroLoaded() -> SherpaOnnxOfflineTtsWrapper? {
        if let existing = kokoroWrapper {
            return existing
        }
        if didAttemptKokoroLoad {
            return nil
        }
        didAttemptKokoroLoad = true

        guard let paths = Self.resolvedKokoroPaths() else {
            lastKokoroError = LBg("未找到 Kokoro 多音色模型文件", "Kokoro multi-voice model files not found")
            return nil
        }

        let kokoroConfig = sherpaOnnxOfflineTtsKokoroModelConfig(
            model: paths.model,
            voices: paths.voices,
            tokens: paths.tokens,
            dataDir: "",
            lengthScale: 1.0,
            dictDir: paths.dictDir,
            lexicon: paths.lexicon,
            lang: ""
        )

        let modelConfig = sherpaOnnxOfflineTtsModelConfig(
            kokoro: kokoroConfig,
            numThreads: 2,
            debug: 0,
            provider: "cpu"
        )

        var ttsConfig = sherpaOnnxOfflineTtsConfig(
            model: modelConfig,
            ruleFsts: paths.ruleFsts,
            maxNumSentences: 1
        )

        let wrapper = SherpaOnnxOfflineTtsWrapper(config: &ttsConfig)
        guard wrapper.tts != nil else {
            lastKokoroError = LBg("Kokoro 多音色模型初始化失败", "Failed to initialize Kokoro multi-voice model")
            return nil
        }

        self.kokoroWrapper = wrapper
        self.lastKokoroError = nil
        return wrapper
    }

    // MARK: - WAV Encoding

    /// Converts normalized [-1, 1] Float32 PCM samples into a clean standard 16-bit mono RIFF WAV buffer
    /// with gentle 8ms fade-in/fade-out and soft peak leveling so playback is warm and click-free.
    private static func encodeWAVData(samples: [Float], sampleRate: Int) -> Data {
        let count = samples.count
        let fadeSamples = min(count / 8, max(1, sampleRate * 8 / 1000))

        var maxPeak: Float = 0.0
        for s in samples {
            let a = abs(s)
            if a > maxPeak { maxPeak = a }
        }
        let gain: Float = maxPeak > 0.01 ? min(1.15, 0.92 / maxPeak) : 1.0

        let bytesPerSample = 2
        let dataSize = count * bytesPerSample
        let totalFileSize = 36 + dataSize

        var wav = Data(capacity: 44 + dataSize)

        wav.append(contentsOf: "RIFF".utf8)
        appendLittleEndian(UInt32(totalFileSize), to: &wav)
        wav.append(contentsOf: "WAVE".utf8)

        wav.append(contentsOf: "fmt ".utf8)
        appendLittleEndian(UInt32(16), to: &wav)
        appendLittleEndian(UInt16(1), to: &wav)
        appendLittleEndian(UInt16(1), to: &wav)
        appendLittleEndian(UInt32(sampleRate), to: &wav)
        appendLittleEndian(UInt32(sampleRate * bytesPerSample), to: &wav)
        appendLittleEndian(UInt16(bytesPerSample), to: &wav)
        appendLittleEndian(UInt16(16), to: &wav)

        wav.append(contentsOf: "data".utf8)
        appendLittleEndian(UInt32(dataSize), to: &wav)

        for i in 0..<count {
            var sample = samples[i] * gain
            if i < fadeSamples {
                sample *= Float(i) / Float(fadeSamples)
            } else if i >= count - fadeSamples {
                sample *= Float(count - 1 - i) / Float(fadeSamples)
            }
            let clamped = max(-1.0, min(1.0, sample))
            let int16Sample = Int16(clamped * Float(Int16.max))
            var le = int16Sample.littleEndian
            withUnsafeBytes(of: &le) { wav.append(contentsOf: $0) }
        }

        return wav
    }

    private static func appendLittleEndian<T: FixedWidthInteger>(_ value: T, to data: inout Data) {
        var le = value.littleEndian
        withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
    }
}
