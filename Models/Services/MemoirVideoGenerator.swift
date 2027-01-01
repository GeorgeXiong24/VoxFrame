import Foundation
import UIKit
import AVFoundation
import CoreGraphics

enum MemoirVideoError: LocalizedError {
    case writerSetupFailed
    case audioMuxFailed
    case exportFailed(String)

    var errorDescription: String? {
        switch self {
        case .writerSetupFailed:
            return LBg("视频画面渲染器启动失败，请重试一次哦。", "Video renderer couldn't start. Please try again.")
        case .audioMuxFailed:
            return LBg("合成语音音轨时遇到了一点小问题，请再试一次。", "Couldn't combine the audio track. Please try again.")
        case .exportFailed(let reason):
            return LBg("导出回忆短视频失败：\(reason)", "Failed to export memoir video: \(reason)")
        }
    }
}

/// 100% On-device WeChat-friendly vertical video postcard (`.mp4`) generator powered by Apple AVFoundation + CoreGraphics.
/// Zero cloud video model or DeepSeek API calls:
/// - Prioritizes the elder's authentic preserved `.m4a` voice clips + synchronized corrected large subtitles.
/// - Automatically falls back to the bundled offline Sherpa-ONNX Matcha-TTS engine for typed-only diaries.
/// - Renders warm cream paper, Polaroid photo with smooth Ken Burns zoom/crossfade, and crisp high-contrast Chinese subtitles.
enum MemoirVideoGenerator {

    private struct SubtitleCue {
        let startTime: Double
        let endTime: Double
        let text: String
    }

    private struct AudioSegment {
        let url: URL
        let duration: Double
        let transcript: String
        let isTemporary: Bool
    }

    // 3:4 Portrait format ideal for WeChat family group playback (sharp & fast ~2-3s hardware H.264 encode)
    private static let videoWidth: Int = 900
    private static let videoHeight: Int = 1200
    private static let fps: Int32 = 24

    // Warm Keepsake Palette matching AppTheme & PDFDiaryGenerator
    private static let paperColor = UIColor(red: 0.984, green: 0.973, blue: 0.953, alpha: 1.0)
    private static let borderColor = UIColor(red: 0.85, green: 0.79, blue: 0.71, alpha: 0.85)
    private static let accentColor = UIColor(red: 0.83, green: 0.39, blue: 0.17, alpha: 1.0)
    private static let accentSoftColor = UIColor(red: 0.84, green: 0.41, blue: 0.18, alpha: 0.12)
    private static let primaryInk = UIColor(red: 0.13, green: 0.15, blue: 0.20, alpha: 1.0)
    private static let secondaryInk = UIColor(red: 0.45, green: 0.45, blue: 0.48, alpha: 1.0)

    /// Generates a playable H.264 + AAC `.mp4` video postcard for `entry` locally on-device.
    static func generateVideoPostcard(
        entry: DiaryEntry,
        photos: [UIImage],
        authorName: String,
        progressHandler: (@Sendable (Double, String) -> Void)? = nil
    ) async throws -> URL {
        progressHandler?(0.06, LBg("正在准备声音与字幕...", "Preparing audio & subtitles..."))

        // 1. Build audio segments (prefer authentic elder `.m4a` clips; fallback to local offline Matcha-TTS WAV)
        let audioSegments = await prepareAudioSegments(for: entry)
        defer {
            for seg in audioSegments where seg.isTemporary {
                try? FileManager.default.removeItem(at: seg.url)
            }
        }

        // 2. Build timeline cues & stitched audio composition
        let introPad: Double = 0.75
        let pauseGap: Double = 0.50
        let outroPad: Double = 1.00

        var cues: [SubtitleCue] = []
        var cursor: Double = introPad
        var audioInserts: [(url: URL, start: Double, duration: Double)] = []

        if !audioSegments.isEmpty {
            for (idx, seg) in audioSegments.enumerated() {
                audioInserts.append((seg.url, cursor, seg.duration))
                let splitCues = splitTranscriptIntoTimedCues(
                    text: seg.transcript,
                    startTime: cursor,
                    duration: seg.duration
                )
                cues.append(contentsOf: splitCues)
                cursor += seg.duration
                if idx + 1 < audioSegments.count {
                    cursor += pauseGap
                }
            }
        } else {
            // Ultra-safe silent slideshow fallback if neither voice clips nor offline TTS are available
            let joined = entry.paragraphs.joined(separator: LBg("。", ". "))
            let fallbackLines = splitIntoShortLines(joined)
            for line in fallbackLines.prefix(12) {
                let dur = max(2.6, min(4.8, Double(line.count) * (line.containsCJK ? 0.18 : 0.08)))
                cues.append(SubtitleCue(startTime: cursor, endTime: cursor + dur, text: line))
                cursor += dur + 0.3
            }
        }

        let totalDuration = max(4.5, cursor + outroPad)
        let normalizedPhotos = photos.map { OldPhotoEnhancerService.normalizeOrientation($0, maxDimension: 1200) }

        // 3. Render silent H.264 video frames to a temp `.mp4`
        let tempVideoURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("vox_vid_raw_\(UUID().uuidString).mp4")
        defer { try? FileManager.default.removeItem(at: tempVideoURL) }

        progressHandler?(0.22, LBg("正在绘制暖纸拍立得画面...", "Rendering keepsake frames..."))
        try await renderVideoFrames(
            entry: entry,
            authorName: authorName,
            photos: normalizedPhotos,
            cues: cues,
            totalDuration: totalDuration,
            outputURL: tempVideoURL,
            progressHandler: progressHandler
        )

        // 4. Mux rendered video + stitched audio track into final compatible `.mp4`
        let finalURL = LocalMemoirStore.makeVideoURL(for: entry.title, diaryID: entry.id)
        try? FileManager.default.removeItem(at: finalURL)

        progressHandler?(0.88, LBg("正在合成微信高清有声短视频...", "Combining audio & video..."))
        if audioInserts.isEmpty {
            try FileManager.default.copyItem(at: tempVideoURL, to: finalURL)
        } else {
            try await muxVideoAndAudio(
                videoURL: tempVideoURL,
                audioInserts: audioInserts,
                totalDuration: totalDuration,
                destinationURL: finalURL
            )
        }

        progressHandler?(1.0, LBg("回忆短视频已生成！", "Memoir video ready!"))
        return finalURL
    }

    // MARK: - Step 1: Prepare Original Elder Voice or Local Offline Neural TTS

    private static func prepareAudioSegments(for entry: DiaryEntry) async -> [AudioSegment] {
        let preserved = entry.availableVoiceClips
        if !preserved.isEmpty {
            var segments: [AudioSegment] = []
            for clip in preserved {
                let asset = AVURLAsset(url: clip.fileURL)
                let loadedDuration = (try? await asset.load(.duration)) ?? CMTime(seconds: clip.durationSeconds, preferredTimescale: 600)
                let seconds = max(0.5, CMTimeGetSeconds(loadedDuration))
                segments.append(AudioSegment(
                    url: clip.fileURL,
                    duration: seconds,
                    transcript: clip.transcript,
                    isTemporary: false
                ))
            }
            if !segments.isEmpty {
                return segments
            }
        }

        // Typed-only diary fallback: synthesize locally via bundled offline Sherpa-ONNX Matcha-TTS (Chinese)
        let joinedBody = entry.paragraphs.joined(separator: "\n")
        guard OfflineNeuralTTSEngine.areModelFilesBundled && joinedBody.containsCJK else { return [] }

        let (preset, speed, silenceScale) = await MainActor.run {
            let tts = TextToSpeechService.shared
            return (tts.currentStylePreset, tts.speedPreset.neuralSpeed, tts.speedPreset.neuralSilenceScale)
        }

        let lines = splitIntoShortLines(entry.paragraphs.joined(separator: "\n"))
        var segments: [AudioSegment] = []

        for line in lines.prefix(18) {
            guard let wavData = await OfflineNeuralTTSEngine.shared.synthesizeToWAV(
                text: line,
                modelKind: preset.modelKind,
                speakerID: preset.speakerID,
                speed: speed,
                silenceScale: silenceScale
            ), !wavData.isEmpty else { continue }

            let tempWAV = FileManager.default.temporaryDirectory
                .appendingPathComponent("vox_tts_\(UUID().uuidString).wav")
            do {
                try wavData.write(to: tempWAV, options: .atomic)
                let asset = AVURLAsset(url: tempWAV)
                let durTime = try await asset.load(.duration)
                let seconds = max(0.5, CMTimeGetSeconds(durTime))
                segments.append(AudioSegment(
                    url: tempWAV,
                    duration: seconds,
                    transcript: line,
                    isTemporary: true
                ))
            } catch {
                try? FileManager.default.removeItem(at: tempWAV)
            }
        }

        return segments
    }

    // MARK: - Step 2: Frame-by-Frame Warm Editorial Video Rendering

    private static func renderVideoFrames(
        entry: DiaryEntry,
        authorName: String,
        photos: [UIImage],
        cues: [SubtitleCue],
        totalDuration: Double,
        outputURL: URL,
        progressHandler: (@Sendable (Double, String) -> Void)?
    ) async throws {
        try await Task.detached(priority: .userInitiated) {
            try? FileManager.default.removeItem(at: outputURL)
            guard let writer = try? AVAssetWriter(outputURL: outputURL, fileType: .mp4) else {
                throw MemoirVideoError.writerSetupFailed
            }

            let videoSettings: [String: Any] = [
                AVVideoCodecKey: AVVideoCodecType.h264,
                AVVideoWidthKey: videoWidth,
                AVVideoHeightKey: videoHeight,
                AVVideoCompressionPropertiesKey: [
                    AVVideoAverageBitRateKey: 3_200_000,
                    AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel
                ]
            ]

            let writerInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
            writerInput.expectsMediaDataInRealTime = false

            let sourceAttrs: [String: Any] = [
                kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA),
                kCVPixelBufferWidthKey as String: videoWidth,
                kCVPixelBufferHeightKey as String: videoHeight,
                kCVPixelBufferCGImageCompatibilityKey as String: true,
                kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
            ]

            let adaptor = AVAssetWriterInputPixelBufferAdaptor(
                assetWriterInput: writerInput,
                sourcePixelBufferAttributes: sourceAttrs
            )

            guard writer.canAdd(writerInput) else {
                throw MemoirVideoError.writerSetupFailed
            }
            writer.add(writerInput)

            guard writer.startWriting() else {
                throw MemoirVideoError.writerSetupFailed
            }
            writer.startSession(atSourceTime: .zero)

            let totalFrames = max(1, Int(ceil(totalDuration * Double(fps))))
            let colorSpace = CGColorSpaceCreateDeviceRGB()
            let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue

            // Pre-render static warm paper header/backdrop once for blazing speed!
            let backdropCG = renderStaticBackdropImage(
                title: entry.displayShortTitle,
                shootingTime: entry.shootingTime,
                location: entry.displayCompactLocation,
                peopleTags: entry.peopleTags,
                authorName: authorName,
                hasOriginalVoice: !entry.availableVoiceClips.isEmpty
            )

            for frameIndex in 0..<totalFrames {
                while !writerInput.isReadyForMoreMediaData {
                    try? await Task.sleep(nanoseconds: 5_000_000)
                }

                let timeSeconds = Double(frameIndex) / Double(fps)
                let presentationTime = CMTime(value: CMTimeValue(frameIndex), timescale: fps)

                guard let pool = adaptor.pixelBufferPool else {
                    throw MemoirVideoError.writerSetupFailed
                }
                var pixelBufferOut: CVPixelBuffer?
                let status = CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &pixelBufferOut)
                guard status == kCVReturnSuccess, let pixelBuffer = pixelBufferOut else {
                    throw MemoirVideoError.writerSetupFailed
                }

                CVPixelBufferLockBaseAddress(pixelBuffer, [])
                if let baseAddr = CVPixelBufferGetBaseAddress(pixelBuffer),
                   let ctx = CGContext(
                    data: baseAddr,
                    width: videoWidth,
                    height: videoHeight,
                    bitsPerComponent: 8,
                    bytesPerRow: CVPixelBufferGetBytesPerRow(pixelBuffer),
                    space: colorSpace,
                    bitmapInfo: bitmapInfo
                   ) {
                    // Flip CGContext to UIKit top-left coordinate system so NSString / UIImage drawing is crisp
                    ctx.translateBy(x: 0, y: CGFloat(videoHeight))
                    ctx.scaleBy(x: 1.0, y: -1.0)

                    UIGraphicsPushContext(ctx)
                    drawDynamicFrame(
                        in: ctx,
                        backdrop: backdropCG,
                        photos: photos,
                        cues: cues,
                        time: timeSeconds,
                        totalDuration: totalDuration
                    )
                    UIGraphicsPopContext()
                }
                CVPixelBufferUnlockBaseAddress(pixelBuffer, [])

                if !adaptor.append(pixelBuffer, withPresentationTime: presentationTime) {
                    throw MemoirVideoError.writerSetupFailed
                }

                if frameIndex % 12 == 0 {
                    let pct = 0.22 + (Double(frameIndex) / Double(totalFrames)) * 0.64
                    let percentInt = Int(Double(frameIndex) / Double(totalFrames) * 100)
                    progressHandler?(pct, LBg("正在绘制回忆短视频画面 (\(percentInt)%)...", "Rendering memoir video (\(percentInt)%)..."))
                }
            }

            writerInput.markAsFinished()
            await withCheckedContinuation { continuation in
                writer.finishWriting {
                    continuation.resume()
                }
            }

            if writer.status != .completed {
                throw MemoirVideoError.exportFailed(writer.error?.localizedDescription ?? LBg("编码未完成", "Encoding did not complete"))
            }
        }.value
    }

    /// Pre-draws the warm alabaster paper frame, corner ornaments, title, metadata badge, and footer seal.
    private static func renderStaticBackdropImage(
        title: String,
        shootingTime: String,
        location: String,
        peopleTags: [String],
        authorName: String,
        hasOriginalVoice: Bool
    ) -> CGImage? {
        let size = CGSize(width: videoWidth, height: videoHeight)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: size, format: format)

        let img = renderer.image { ctx in
            let cg = ctx.cgContext
            let fullRect = CGRect(origin: .zero, size: size)

            // 1. Warm cream paper fill
            paperColor.setFill()
            cg.fill(fullRect)

            // 2. Delicate double keepsake border
            let outer = fullRect.insetBy(dx: 28, dy: 28)
            borderColor.setStroke()
            let outerPath = UIBezierPath(roundedRect: outer, cornerRadius: 18)
            outerPath.lineWidth = 1.8
            outerPath.stroke()

            let inner = fullRect.insetBy(dx: 38, dy: 38)
            borderColor.withAlphaComponent(0.45).setStroke()
            let innerPath = UIBezierPath(roundedRect: inner, cornerRadius: 12)
            innerPath.lineWidth = 1.0
            innerPath.stroke()

            // Corner ornaments
            let arm: CGFloat = 22
            let cRect = outer.insetBy(dx: 12, dy: 12)
            cg.saveGState()
            accentColor.withAlphaComponent(0.55).setStroke()
            cg.setLineWidth(2.6)
            cg.setLineCap(.round)
            let corners: [(CGPoint, CGPoint, CGPoint)] = [
                (CGPoint(x: cRect.minX, y: cRect.minY + arm), CGPoint(x: cRect.minX, y: cRect.minY), CGPoint(x: cRect.minX + arm, y: cRect.minY)),
                (CGPoint(x: cRect.maxX - arm, y: cRect.minY), CGPoint(x: cRect.maxX, y: cRect.minY), CGPoint(x: cRect.maxX, y: cRect.minY + arm)),
                (CGPoint(x: cRect.minX, y: cRect.maxY - arm), CGPoint(x: cRect.minX, y: cRect.maxY), CGPoint(x: cRect.minX + arm, y: cRect.maxY)),
                (CGPoint(x: cRect.maxX - arm, y: cRect.maxY), CGPoint(x: cRect.maxX, y: cRect.maxY), CGPoint(x: cRect.maxX, y: cRect.maxY - arm))
            ]
            for (p1, p2, p3) in corners {
                cg.move(to: p1); cg.addLine(to: p2); cg.addLine(to: p3)
            }
            cg.strokePath()
            cg.restoreGState()

            // 3. Eyebrow label
            let isEn = AppLanguageSettings.currentLanguage.isEnglish
            let eyebrow = (hasOriginalVoice
                           ? (isEn ? "✦  VoxFrame  ·  Original Voice Keepsake  ✦" : "✦  VoxFrame 话影  ·  长辈原声珍藏  ✦")
                           : (isEn ? "✦  VoxFrame  ·  Memory Video Postcard  ✦" : "✦  VoxFrame 话影  ·  光阴回忆明信片  ✦")) as NSString
            let eyebrowAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont(name: "PingFangSC-Medium", size: 20) ?? UIFont.systemFont(ofSize: 20, weight: .medium),
                .foregroundColor: accentColor.withAlphaComponent(0.88)
            ]
            let ebSize = eyebrow.size(withAttributes: eyebrowAttrs)
            eyebrow.draw(at: CGPoint(x: (size.width - ebSize.width) / 2, y: 66), withAttributes: eyebrowAttrs)

            // 4. Title
            let titleStyle = NSMutableParagraphStyle()
            titleStyle.alignment = .center
            titleStyle.lineBreakMode = .byTruncatingTail
            let titleAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont(name: "PingFangSC-Semibold", size: 42) ?? UIFont.boldSystemFont(ofSize: 42),
                .foregroundColor: primaryInk,
                .paragraphStyle: titleStyle
            ]
            let titleNS = title as NSString
            titleNS.draw(in: CGRect(x: 68, y: 108, width: size.width - 136, height: 60), withAttributes: titleAttrs)

            // 5. Metadata badge (Time · Location · People)
            var parts: [String] = []
            if !shootingTime.isEmpty { parts.append(shootingTime) }
            if !location.isEmpty { parts.append(location) }
            if !peopleTags.isEmpty {
                parts.append(peopleTags.prefix(3).joined(separator: isEn ? ", " : "、"))
            }
            if !parts.isEmpty {
                let metaText = parts.joined(separator: "  ·  ") as NSString
                let metaAttrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont(name: "PingFangSC-Medium", size: 22) ?? UIFont.systemFont(ofSize: 22, weight: .medium),
                    .foregroundColor: accentColor
                ]
                let metaSize = metaText.size(withAttributes: metaAttrs)
                let pillW = min(size.width - 120, metaSize.width + 44)
                let pillH: CGFloat = 42
                let pillRect = CGRect(x: (size.width - pillW) / 2, y: 174, width: pillW, height: pillH)
                let pillPath = UIBezierPath(roundedRect: pillRect, cornerRadius: pillH / 2)
                accentSoftColor.setFill()
                pillPath.fill()
                metaText.draw(
                    in: CGRect(x: pillRect.minX + 16, y: pillRect.midY - metaSize.height / 2, width: pillW - 32, height: metaSize.height + 4),
                    withAttributes: metaAttrs
                )
            }

            // 6. Footer Keepsake Signature & Terracotta Seal
            let footerText = (isEn ? "\(authorName)'s Cherished Moments  ·  VoxFrame" : "「\(authorName)」的珍藏光阴  ·  VoxFrame 话影") as NSString
            let footerAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont(name: "PingFangSC-Regular", size: 20) ?? UIFont.systemFont(ofSize: 20),
                .foregroundColor: secondaryInk.withAlphaComponent(0.85)
            ]
            let fSize = footerText.size(withAttributes: footerAttrs)
            let sealSize: CGFloat = 34
            let totalFooterW = fSize.width + 14 + sealSize
            let startX = (size.width - totalFooterW) / 2
            let centerY: CGFloat = size.height - 66

            footerText.draw(at: CGPoint(x: startX, y: centerY - fSize.height / 2), withAttributes: footerAttrs)

            let sealRect = CGRect(x: startX + fSize.width + 14, y: centerY - sealSize / 2, width: sealSize, height: sealSize)
            let sealPath = UIBezierPath(roundedRect: sealRect, cornerRadius: 7)
            accentColor.setFill()
            sealPath.fill()

            let sealChar = (isEn ? "M" : "忆") as NSString
            let sealAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont(name: "PingFangSC-Semibold", size: 19) ?? UIFont.boldSystemFont(ofSize: 19),
                .foregroundColor: UIColor.white
            ]
            let sSize = sealChar.size(withAttributes: sealAttrs)
            sealChar.draw(at: CGPoint(x: sealRect.midX - sSize.width / 2, y: sealRect.midY - sSize.height / 2), withAttributes: sealAttrs)
        }
        return img.cgImage
    }

    private static func drawDynamicFrame(
        in ctx: CGContext,
        backdrop: CGImage?,
        photos: [UIImage],
        cues: [SubtitleCue],
        time: Double,
        totalDuration: Double
    ) {
        let size = CGSize(width: videoWidth, height: videoHeight)
        if let backdrop {
            // Draw pre-rendered backdrop (flip back momentarily for CGContext.draw image)
            ctx.saveGState()
            ctx.translateBy(x: 0, y: size.height)
            ctx.scaleBy(x: 1.0, y: -1.0)
            ctx.draw(backdrop, in: CGRect(origin: .zero, size: size))
            ctx.restoreGState()
        } else {
            paperColor.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
        }

        // Polaroid Photo Card Area (y: 242 ... 888)
        let cardRect = CGRect(x: 72, y: 242, width: size.width - 144, height: 646)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 8), blur: 20, color: UIColor.black.withAlphaComponent(0.11).cgColor)
        let cardPath = UIBezierPath(roundedRect: cardRect, cornerRadius: 18)
        UIColor.white.setFill()
        cardPath.fill()
        ctx.restoreGState()

        borderColor.withAlphaComponent(0.6).setStroke()
        cardPath.lineWidth = 1.5
        cardPath.stroke()

        let photoInnerRect = CGRect(
            x: cardRect.minX + 18,
            y: cardRect.minY + 18,
            width: cardRect.width - 36,
            height: cardRect.height - 68
        )

        if !photos.isEmpty {
            let segmentDur = totalDuration / Double(photos.count)
            let rawIdx = Int(floor(time / max(segmentDur, 0.1)))
            let currentIdx = min(max(0, rawIdx), photos.count - 1)
            let localT = max(0, min(1, (time - Double(currentIdx) * segmentDur) / max(segmentDur, 0.1)))

            ctx.saveGState()
            UIBezierPath(roundedRect: photoInnerRect, cornerRadius: 10).addClip()

            // Smooth gentle Ken Burns zoom (1.00 -> 1.07)
            let zoomScale = 1.0 + CGFloat(localT) * 0.07
            drawAspectFill(image: photos[currentIdx], in: photoInnerRect, zoomScale: zoomScale, alpha: 1.0)

            // Smooth 0.55s crossfade into the next photo near the boundary
            let timeRemainingInPhoto = Double(currentIdx + 1) * segmentDur - time
            if currentIdx + 1 < photos.count && timeRemainingInPhoto < 0.55 {
                let fadeAlpha = CGFloat(max(0, min(1, 1.0 - timeRemainingInPhoto / 0.55)))
                drawAspectFill(image: photos[currentIdx + 1], in: photoInnerRect, zoomScale: 1.0, alpha: fadeAlpha)
            }
            ctx.restoreGState()

            // Photo index label on bottom Polaroid mat
            let cap = (photos.count > 1
                       ? LBg("珍藏影像 · 0\(currentIdx + 1) / 0\(photos.count)", "Keepsake Photo · 0\(currentIdx + 1) / 0\(photos.count)")
                       : LBg("珍藏影像", "Keepsake Photo")) as NSString
            let capAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont(name: "PingFangSC-Regular", size: 19) ?? UIFont.systemFont(ofSize: 19),
                .foregroundColor: secondaryInk.withAlphaComponent(0.85)
            ]
            let capSize = cap.size(withAttributes: capAttrs)
            cap.draw(
                at: CGPoint(x: cardRect.maxX - 24 - capSize.width, y: photoInnerRect.maxY + 14),
                withAttributes: capAttrs
            )
        } else {
            // Photo-free Era Topic memoir visual centerpiece
            ctx.saveGState()
            UIBezierPath(roundedRect: photoInnerRect, cornerRadius: 10).addClip()
            accentSoftColor.setFill()
            ctx.fill(photoInnerRect)
            ctx.restoreGState()

            let quoteMark = LBg("“ 岁月留声 ”", "“ Voices Through Time ”") as NSString
            let qAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont(name: "PingFangSC-Semibold", size: 40) ?? UIFont.boldSystemFont(ofSize: 40),
                .foregroundColor: accentColor.withAlphaComponent(0.75)
            ]
            let qSize = quoteMark.size(withAttributes: qAttrs)
            quoteMark.draw(
                at: CGPoint(x: photoInnerRect.midX - qSize.width / 2, y: photoInnerRect.midY - qSize.height / 2),
                withAttributes: qAttrs
            )
        }

        // Large High-Contrast Elderly-Friendly Subtitle Box (y: 916 ... 1084)
        let activeCue = cues.first(where: { time >= $0.startTime - 0.08 && time <= $0.endTime + 0.12 })
        if let cue = activeCue {
            let subRect = CGRect(x: 68, y: 916, width: size.width - 136, height: 164)
            let subPath = UIBezierPath(roundedRect: subRect, cornerRadius: 22)
            UIColor.white.withAlphaComponent(0.94).setFill()
            subPath.fill()
            accentColor.withAlphaComponent(0.28).setStroke()
            subPath.lineWidth = 1.6
            subPath.stroke()

            let paraStyle = NSMutableParagraphStyle()
            paraStyle.alignment = .center
            paraStyle.lineSpacing = 10
            paraStyle.lineBreakMode = .byTruncatingTail

            let fontSize: CGFloat = cue.text.containsCJK
                ? (cue.text.count > 26 ? 31 : 35)
                : (cue.text.count > 44 ? 26 : 30)
            let subAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont(name: "PingFangSC-Semibold", size: fontSize) ?? UIFont.boldSystemFont(ofSize: fontSize),
                .foregroundColor: primaryInk,
                .paragraphStyle: paraStyle
            ]

            let subNS = cue.text as NSString
            let textMaxRect = subRect.insetBy(dx: 28, dy: 18)
            let measured = subNS.boundingRect(
                with: CGSize(width: textMaxRect.width, height: textMaxRect.height),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: subAttrs,
                context: nil
            )
            let drawY = subRect.midY - min(measured.height, textMaxRect.height) / 2
            subNS.draw(
                in: CGRect(x: textMaxRect.minX, y: drawY, width: textMaxRect.width, height: min(measured.height + 6, textMaxRect.height)),
                withAttributes: subAttrs
            )
        }
    }

    private static func drawAspectFill(image: UIImage, in rect: CGRect, zoomScale: CGFloat, alpha: CGFloat) {
        let imgAspect = image.size.width / max(image.size.height, 1)
        let rectAspect = rect.width / max(rect.height, 1)

        var drawW: CGFloat
        var drawH: CGFloat
        if imgAspect > rectAspect {
            drawH = rect.height * zoomScale
            drawW = drawH * imgAspect
        } else {
            drawW = rect.width * zoomScale
            drawH = drawW / max(imgAspect, 0.01)
        }

        let drawRect = CGRect(
            x: rect.midX - drawW / 2,
            y: rect.midY - drawH / 2,
            width: drawW,
            height: drawH
        )
        image.draw(in: drawRect, blendMode: .normal, alpha: alpha)
    }

    // MARK: - Step 3: Audio + Video Muxing

    private static func muxVideoAndAudio(
        videoURL: URL,
        audioInserts: [(url: URL, start: Double, duration: Double)],
        totalDuration: Double,
        destinationURL: URL
    ) async throws {
        let composition = AVMutableComposition()
        let videoAsset = AVURLAsset(url: videoURL)

        guard let sourceVideoTrack = try await videoAsset.loadTracks(withMediaType: .video).first,
              let compVideoTrack = composition.addMutableTrack(
                withMediaType: .video,
                preferredTrackID: kCMPersistentTrackID_Invalid
              ) else {
            throw MemoirVideoError.audioMuxFailed
        }

        let videoDuration = try await videoAsset.load(.duration)
        try compVideoTrack.insertTimeRange(
            CMTimeRange(start: .zero, duration: videoDuration),
            of: sourceVideoTrack,
            at: .zero
        )

        if let compAudioTrack = composition.addMutableTrack(
            withMediaType: .audio,
            preferredTrackID: kCMPersistentTrackID_Invalid
        ) {
            for item in audioInserts {
                let audioAsset = AVURLAsset(url: item.url)
                guard let srcAudio = try? await audioAsset.loadTracks(withMediaType: .audio).first,
                      let dur = try? await audioAsset.load(.duration) else { continue }
                let insertAt = CMTime(seconds: item.start, preferredTimescale: 600)
                try? compAudioTrack.insertTimeRange(
                    CMTimeRange(start: .zero, duration: dur),
                    of: srcAudio,
                    at: insertAt
                )
            }
        }

        guard let exportSession = AVAssetExportSession(
            asset: composition,
            presetName: AVAssetExportPresetHighestQuality
        ) else {
            throw MemoirVideoError.audioMuxFailed
        }

        exportSession.outputURL = destinationURL
        exportSession.outputFileType = .mp4
        exportSession.shouldOptimizeForNetworkUse = true

        await exportSession.export()

        if exportSession.status != .completed {
            throw MemoirVideoError.exportFailed(exportSession.error?.localizedDescription ?? LBg("音频合成失败", "Audio muxing failed"))
        }
    }

    // MARK: - Subtitle Chunking Helpers

    private static func splitTranscriptIntoTimedCues(
        text: String,
        startTime: Double,
        duration: Double
    ) -> [SubtitleCue] {
        let lines = splitIntoShortLines(text, maxChars: text.containsCJK ? 28 : 54)
        guard !lines.isEmpty else { return [] }
        let totalChars = max(1, lines.reduce(0) { $0 + $1.count })
        var cursor = startTime
        var result: [SubtitleCue] = []

        for (idx, line) in lines.enumerated() {
            let proportion = Double(line.count) / Double(totalChars)
            let segDur = idx == lines.count - 1 ? max(0.3, (startTime + duration) - cursor) : max(0.35, duration * proportion)
            result.append(SubtitleCue(startTime: cursor, endTime: cursor + segDur, text: line))
            cursor += segDur
        }
        return result
    }

    private static func splitIntoShortLines(_ raw: String, maxChars: Int = 30) -> [String] {
        let clean = raw
            .replacingOccurrences(of: "\r", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return [] }

        // For English / non-CJK text, split cleanly on sentence boundaries and spaces (never mid-word)
        if !clean.containsCJK {
            let limit = max(maxChars, 48)
            let words = clean.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }
            var lines: [String] = []
            var current = ""
            for word in words {
                let candidate = current.isEmpty ? word : "\(current) \(word)"
                if candidate.count > limit && !current.isEmpty {
                    lines.append(current)
                    current = word
                } else {
                    current = candidate
                }
                if let last = current.last, ".!?;".contains(last), current.count >= limit / 2 {
                    lines.append(current)
                    current = ""
                }
            }
            if !current.isEmpty { lines.append(current) }
            return lines
        }

        let hardBreaks: Set<Character> = ["。", "！", "？", "；", "\n", "!", "?", ";"]
        let softBreaks: Set<Character> = ["，", "、", ",", "："]

        var lines: [String] = []
        var buffer = ""
        for ch in clean {
            if ch == "\n" {
                let t = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
                if !t.isEmpty { lines.append(t) }
                buffer = ""
                continue
            }
            buffer.append(ch)
            if hardBreaks.contains(ch) {
                let t = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
                if !t.isEmpty { lines.append(t) }
                buffer = ""
            } else if buffer.count >= maxChars - 6 && softBreaks.contains(ch) {
                let t = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
                if !t.isEmpty { lines.append(t) }
                buffer = ""
            } else if buffer.count >= maxChars {
                let t = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
                if !t.isEmpty { lines.append(t) }
                buffer = ""
            }
        }
        let tail = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
        if !tail.isEmpty { lines.append(tail) }
        return lines
    }
}
