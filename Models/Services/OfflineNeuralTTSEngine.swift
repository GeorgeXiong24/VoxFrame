import Foundation
import SherpaOnnx

/// On-device offline Mandarin neural TTS engine powered by Sherpa-ONNX + Matcha-TTS (Data Baker zh) + Vocos 22kHz.
/// Synthesizes warm, authentic Standard Mandarin female speech locally in ~0.2-0.4s with ZERO internet access,
/// ZERO API keys, and native Chinese date/number/phone text normalization.
actor OfflineNeuralTTSEngine {
    static let shared = OfflineNeuralTTSEngine()

    private var ttsWrapper: SherpaOnnxOfflineTtsWrapper?
    private var didAttemptLoad: Bool = false
    private var lastLoadError: String? = nil

    /// Returns whether the bundled Matcha-TTS ONNX model files exist inside the app bundle.
    nonisolated static var areModelFilesBundled: Bool {
        resolvedModelPaths() != nil
    }

    struct ModelPaths {
        let acousticModel: String
        let vocoder: String
        let lexicon: String
        let tokens: String
        let ruleFsts: String
        let dictDir: String
    }

    nonisolated static func resolvedModelPaths() -> ModelPaths? {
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

        return ModelPaths(
            acousticModel: acousticPath,
            vocoder: vocoderPath,
            lexicon: lexiconPath,
            tokens: tokensPath,
            ruleFsts: ruleFsts,
            dictDir: dictDir
        )
    }

    /// Preloads the neural TTS model in the background so the very first spoken reply plays instantaneously.
    func warmUp() {
        _ = ensureLoaded()
    }

    func isEngineReady() -> Bool {
        ensureLoaded() != nil
    }

    func loadStatusDescription() -> String {
        if ensureLoaded() != nil {
            return "离线神经语音已就绪 · 无需联网 · 极速出声"
        }
        return lastLoadError ?? "离线语音模型未加载"
    }

    /// Synthesizes Mandarin Chinese text into an in-memory 16-bit PCM WAV `Data` buffer off the main thread.
    func synthesizeToWAV(
        text: String,
        speed: Float,
        silenceScale: Float
    ) -> Data? {
        guard let wrapper = ensureLoaded() else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        var genConfig = SherpaOnnxGenerationConfigSwift()
        genConfig.sid = 0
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

    // MARK: - Private Loading & WAV Encoding

    private func ensureLoaded() -> SherpaOnnxOfflineTtsWrapper? {
        if let existing = ttsWrapper {
            return existing
        }
        if didAttemptLoad {
            return nil
        }
        didAttemptLoad = true

        guard let paths = Self.resolvedModelPaths() else {
            lastLoadError = "未找到离线语音模型文件（TTSModels）"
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
            maxNumSentences: 2
        )

        let wrapper = SherpaOnnxOfflineTtsWrapper(config: &ttsConfig)
        guard wrapper.tts != nil else {
            lastLoadError = "离线语音模型初始化失败"
            return nil
        }

        self.ttsWrapper = wrapper
        self.lastLoadError = nil
        return wrapper
    }

    /// Converts normalized [-1, 1] Float32 PCM samples into a clean standard 16-bit mono RIFF WAV buffer
    /// with gentle 8ms fade-in/fade-out and soft peak leveling so playback is warm and click-free.
    private static func encodeWAVData(samples: [Float], sampleRate: Int) -> Data {
        let count = samples.count
        let fadeSamples = min(count / 8, max(1, sampleRate * 8 / 1000))

        // Gentle peak normalization so volume stays warm and consistent without clipping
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

        // RIFF header
        wav.append(contentsOf: "RIFF".utf8)
        appendLittleEndian(UInt32(totalFileSize), to: &wav)
        wav.append(contentsOf: "WAVE".utf8)

        // fmt chunk
        wav.append(contentsOf: "fmt ".utf8)
        appendLittleEndian(UInt32(16), to: &wav) // PCM chunk size
        appendLittleEndian(UInt16(1), to: &wav)  // PCM audio format
        appendLittleEndian(UInt16(1), to: &wav)  // Mono
        appendLittleEndian(UInt32(sampleRate), to: &wav)
        appendLittleEndian(UInt32(sampleRate * bytesPerSample), to: &wav) // Byte rate
        appendLittleEndian(UInt16(bytesPerSample), to: &wav)              // Block align
        appendLittleEndian(UInt16(16), to: &wav)                          // Bits per sample

        // data chunk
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
