import Foundation
import UIKit
import Vision

/// 100% On-device Apple Vision face bounding-box detector for elderly group photo "点脸认亲".
/// Detects human faces in ~15ms locally, normalizes to top-left SwiftUI coordinates (0...1),
/// and orders them cleanly from left to right so structured person tags can be fed as crisp text to DeepSeek.
enum FaceTaggingService {
    static func detectFaces(in image: UIImage) async -> [PhotoFaceTag] {
        await Task.detached(priority: .userInitiated) {
            let normalized = OldPhotoEnhancerService.normalizeOrientation(image, maxDimension: 1400)
            guard let cgImage = normalized.cgImage else { return [] }

            let request = VNDetectFaceRectanglesRequest()
            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            try? handler.perform([request])

            guard let results = request.results, !results.isEmpty else { return [] }

            // Filter tiny background passerby faces (< 3.5% width or height) and keep up to 10 clear faces
            let meaningful = results
                .filter { $0.boundingBox.width >= 0.035 && $0.boundingBox.height >= 0.035 }
                .sorted { $0.boundingBox.midX < $1.boundingBox.midX }
                .prefix(10)

            return meaningful.map { obs in
                let box = obs.boundingBox
                // Convert Vision bottom-left origin -> SwiftUI top-left origin
                let topLeftRect = CGRect(
                    x: max(0, min(1, box.origin.x)),
                    y: max(0, min(1, 1.0 - box.origin.y - box.size.height)),
                    width: min(1, box.size.width),
                    height: min(1, box.size.height)
                )
                return PhotoFaceTag(normalizedRect: topLeftRect, personName: "")
            }
        }.value
    }
}
