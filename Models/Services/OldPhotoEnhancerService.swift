import Foundation
import UIKit
import Vision
import CoreImage

/// Output of on-device physical old photo processing: perspective-flattened crop, gentle faded-photo enhancement,
/// and optional Vision OCR date clue extracted from vintage film corner stamps (e.g. "'98 10 18").
struct ProcessedScannedPhoto {
    let originalImage: UIImage
    let flattenedImage: UIImage
    let enhancedImage: UIImage
    let didDetectRectangle: Bool
    let ocrDateClue: String?
}

/// 100% On-device physical photo rectification, gentle contrast/clarity restoration, and vintage date-stamp OCR.
/// Powered solely by Apple Vision + CoreImage (zero cloud LLM or external dependencies).
enum OldPhotoEnhancerService {
    private static let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    /// Processes a photographed physical print on a background thread:
    /// 1. Normalizes orientation to `.up`
    /// 2. Detects the 4 corners of the physical photo (supports tilted anti-glare angles up to ~28°)
    /// 3. Applies `CIPerspectiveCorrection` to remove the table background & straighten edges
    /// 4. Produces a gently restored variant (`CIHighlightShadowAdjust` + `CIColorControls` + `CISharpenLuminance`)
    /// 5. Runs offline `VNRecognizeTextRequest` to catch vintage corner film date stamps or handwritten years
    static func processCapturedPhysicalPhoto(_ rawImage: UIImage) async -> ProcessedScannedPhoto {
        await Task.detached(priority: .userInitiated) {
            let normalized = normalizeOrientation(rawImage, maxDimension: 2200)
            guard let cgImage = normalized.cgImage else {
                return ProcessedScannedPhoto(
                    originalImage: normalized,
                    flattenedImage: normalized,
                    enhancedImage: normalized,
                    didDetectRectangle: false,
                    ocrDateClue: nil
                )
            }

            let rectObservation = detectBestPhotoRectangle(in: cgImage)
            let flattened: UIImage
            let didCrop: Bool
            if let obs = rectObservation,
               let warped = perspectiveFlatten(cgImage: cgImage, observation: obs) {
                flattened = warped
                didCrop = true
            } else {
                flattened = normalized
                didCrop = false
            }

            let enhanced = applyGentleOldPhotoEnhancement(to: flattened) ?? flattened
            let dateClue = extractVintageDateClue(from: flattened)

            return ProcessedScannedPhoto(
                originalImage: normalized,
                flattenedImage: flattened,
                enhancedImage: enhanced,
                didDetectRectangle: didCrop,
                ocrDateClue: dateClue
            )
        }.value
    }

    /// Lightweight helper to extract a vintage date stamp or handwritten year from ANY old photo on-device.
    static func extractVintageDateClue(from image: UIImage) -> String? {
        guard let cgImage = normalizeOrientation(image, maxDimension: 1400).cgImage else { return nil }

        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["zh-Hans", "en-US"]
        request.usesLanguageCorrection = false

        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        try? handler.perform([request])

        guard let observations = request.results, !observations.isEmpty else { return nil }
        let candidates = observations.compactMap { $0.topCandidates(1).first?.string }

        for rawText in candidates {
            let text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }

            // Match full 4-digit film date or handwritten date: "1998 10 18", "1998.10.18", "1998年10月"
            if let range = text.range(of: #"(19[5-9]\d|20[0-2]\d)[\s\.\-/年]+(0?[1-9]|1[0-2])(?:[\s\.\-/月]+(0?[1-9]|[12]\d|3[01])日?)?"#, options: .regularExpression) {
                let matched = String(text[range])
                return formatMatchedDateClue(matched)
            }

            // Match classic 1980s/1990s quartz orange film corner stamp: "'98 10 18" or "'89 5 1"
            if let range = text.range(of: #"['’`]\s*([789]\d)[\s\.\-/]+(0?[1-9]|1[0-2])[\s\.\-/]+(0?[1-9]|[12]\d|3[01])"#, options: .regularExpression) {
                let matched = String(text[range])
                let digits = matched
                    .components(separatedBy: CharacterSet.decimalDigits.inverted)
                    .filter { !$0.isEmpty }
                if digits.count >= 3, let yy = Int(digits[0]), let m = Int(digits[1]), let d = Int(digits[2]) {
                    let fullYear = yy >= 50 ? (1900 + yy) : (2000 + yy)
                    return formatYMD(year: fullYear, month: m, day: d)
                }
            }

            // Match standalone clear year with Chinese "年" (e.g. "1986年秋")
            if let range = text.range(of: #"(19[5-9]\d|20[0-2]\d)年(?:[春夏秋冬])?"#, options: .regularExpression) {
                return String(text[range])
            }
        }
        return nil
    }

    private static func formatMatchedDateClue(_ raw: String) -> String {
        let digits = raw
            .components(separatedBy: CharacterSet.decimalDigits.inverted)
            .filter { !$0.isEmpty }
        guard !digits.isEmpty else { return raw }
        if digits.count >= 3, let y = Int(digits[0]), let m = Int(digits[1]), let d = Int(digits[2]) {
            return formatYMD(year: y, month: m, day: d)
        } else if digits.count >= 2, let y = Int(digits[0]), let m = Int(digits[1]) {
            if AppLanguageSettings.currentLanguage.isEnglish {
                let comps = DateComponents(year: y, month: m, day: 1)
                if let date = Calendar(identifier: .gregorian).date(from: comps) {
                    let f = DateFormatter()
                    f.locale = Locale(identifier: "en_US")
                    f.dateFormat = "MMM yyyy"
                    return f.string(from: date)
                }
                return "\(y)-\(m)"
            }
            return "\(y)年\(m)月"
        }
        return AppLanguageSettings.currentLanguage.isEnglish ? digits[0] : "\(digits[0])年"
    }

    private static func formatYMD(year: Int, month: Int, day: Int) -> String {
        if AppLanguageSettings.currentLanguage.isEnglish {
            let comps = DateComponents(year: year, month: month, day: day)
            if let date = Calendar(identifier: .gregorian).date(from: comps) {
                let f = DateFormatter()
                f.locale = Locale(identifier: "en_US")
                f.dateFormat = "MMM d, yyyy"
                return f.string(from: date)
            }
            return "\(year)-\(month)-\(day)"
        }
        return "\(year)年\(month)月\(day)日"
    }

    // MARK: - Vision Rectangle Detection + CoreImage Perspective Warping

    static func detectBestPhotoRectangle(in cgImage: CGImage) -> VNRectangleObservation? {
        let request = VNDetectRectanglesRequest()
        request.minimumAspectRatio = 0.35
        request.maximumAspectRatio = 1.0
        request.minimumSize = 0.22
        request.quadratureTolerance = 28.0 // Generous angle tolerance so elders can tilt to avoid ceiling glare!
        request.minimumConfidence = 0.55
        request.maximumObservations = 1

        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        try? handler.perform([request])
        return request.results?.first
    }

    private static func perspectiveFlatten(cgImage: CGImage, observation: VNRectangleObservation) -> UIImage? {
        let ciImage = CIImage(cgImage: cgImage)
        let w = ciImage.extent.width
        let h = ciImage.extent.height

        func denormalize(_ p: CGPoint) -> CIVector {
            CIVector(x: p.x * w, y: p.y * h)
        }

        guard let filter = CIFilter(name: "CIPerspectiveCorrection") else { return nil }
        filter.setValue(ciImage, forKey: kCIInputImageKey)
        filter.setValue(denormalize(observation.topLeft), forKey: "inputTopLeft")
        filter.setValue(denormalize(observation.topRight), forKey: "inputTopRight")
        filter.setValue(denormalize(observation.bottomLeft), forKey: "inputBottomLeft")
        filter.setValue(denormalize(observation.bottomRight), forKey: "inputBottomRight")

        guard let output = filter.outputImage else { return nil }
        let croppedExtent = output.extent.integral
        guard croppedExtent.width >= 120, croppedExtent.height >= 120,
              let outCG = ciContext.createCGImage(output, from: croppedExtent) else {
            return nil
        }
        return UIImage(cgImage: outCG, scale: 1.0, orientation: .up)
    }

    /// Subtle, natural clarity & tone recovery for faded paper prints (never over-processed or plastic).
    static func applyGentleOldPhotoEnhancement(to image: UIImage) -> UIImage? {
        guard let cgImage = image.cgImage else { return nil }
        var current = CIImage(cgImage: cgImage)

        // 1. Lift slightly muddy shadows & tame bright specular table-glare highlights
        if let hs = CIFilter(name: "CIHighlightShadowAdjust") {
            hs.setValue(current, forKey: kCIInputImageKey)
            hs.setValue(0.24, forKey: "inputShadowAmount")
            hs.setValue(0.86, forKey: "inputHighlightAmount")
            if let out = hs.outputImage { current = out }
        }

        // 2. Gentle contrast & natural warmth boost for washed-out prints
        if let color = CIFilter(name: "CIColorControls") {
            color.setValue(current, forKey: kCIInputImageKey)
            color.setValue(1.08, forKey: kCIInputContrastKey)
            color.setValue(1.06, forKey: kCIInputSaturationKey)
            color.setValue(0.015, forKey: kCIInputBrightnessKey)
            if let out = color.outputImage { current = out }
        }

        // 3. Crisp facial & detail micro-sharpening
        if let sharpen = CIFilter(name: "CISharpenLuminance") {
            sharpen.setValue(current, forKey: kCIInputImageKey)
            sharpen.setValue(0.32, forKey: kCIInputSharpnessKey)
            if let out = sharpen.outputImage { current = out }
        }

        guard let outCG = ciContext.createCGImage(current, from: current.extent) else { return nil }
        return UIImage(cgImage: outCG, scale: 1.0, orientation: .up)
    }

    static func normalizeOrientation(_ image: UIImage, maxDimension: CGFloat) -> UIImage {
        let pixelW = image.size.width * image.scale
        let pixelH = image.size.height * image.scale
        let longest = max(pixelW, pixelH)
        let ratio = (longest > maxDimension && longest > 0) ? (maxDimension / longest) : 1.0
        let targetSize = CGSize(width: max(1, floor(pixelW * ratio)), height: max(1, floor(pixelH * ratio)))

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
    }
}
