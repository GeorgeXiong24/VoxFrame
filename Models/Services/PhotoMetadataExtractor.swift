import Foundation
import ImageIO
import CoreLocation
import Photos

/// Extracted capture metadata from photo EXIF / GPS / optional PHAsset lookup / on-device vintage date-stamp OCR.
struct PhotoMetadata: Codable, Equatable {
    var captureDateText: String?
    var locationText: String?
    var latitude: Double?
    var longitude: Double?
    /// Optional on-device Vision OCR clue (e.g. orange film date stamp "'98 10 18" on scanned physical photos).
    var ocrDateClue: String? = nil
    /// Optional PHAsset localIdentifier so Home Album Discovery won't repeatedly suggest already-chatted photos.
    var assetIdentifier: String? = nil

    var hasAnyInfo: Bool {
        !(captureDateText ?? "").isEmpty || !(locationText ?? "").isEmpty || !(ocrDateClue ?? "").isEmpty
    }

    var conciseDescription: String {
        let isEn = AppLanguageSettings.currentLanguage.isEnglish
        var parts: [String] = []
        if let date = captureDateText, !date.isEmpty {
            parts.append(isEn ? "Taken around \(date)" : "拍摄时间约 \(date)")
        } else if let clue = ocrDateClue, !clue.isEmpty {
            parts.append(isEn ? "Print date stamp: \(clue)" : "相纸印记线索：\(clue)")
        }
        if let loc = locationText, !loc.isEmpty {
            parts.append(isEn ? "Near \(loc)" : "拍摄地点约 \(loc)")
        }
        if parts.isEmpty {
            return isEn ? "No capture date or location found" : "未能读取到拍摄时间和地点"
        }
        return parts.joined(separator: isEn ? " · " : "，")
    }

    static func combinedSummary(from list: [PhotoMetadata]) -> String {
        let isEn = AppLanguageSettings.currentLanguage.isEnglish
        let valid = list.filter { $0.hasAnyInfo }
        guard !valid.isEmpty else {
            return isEn
                ? "No capture time or location metadata was found in the photo; kindly ask the user."
                : "未从照片文件中读取到拍摄时间和拍摄地点，请亲切地询问用户。"
        }
        if valid.count == 1 {
            return valid[0].conciseDescription
        }
        return valid.enumerated()
            .map { isEn ? "Photo \($0.offset + 1): \($0.element.conciseDescription)" : "第\($0.offset + 1)张：\($0.element.conciseDescription)" }
            .joined(separator: isEn ? "; " : "；")
    }
}

enum PhotoMetadataExtractor {

    private static let exifDateParser: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy:MM:dd HH:mm:ss"
        return f
    }()

    private static let chineseDisplayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh-CN")
        f.dateFormat = "yyyy年M月d日 HH:mm"
        return f
    }()

    private static let englishDisplayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.dateFormat = "MMM d, yyyy HH:mm"
        return f
    }()

    /// Extracts EXIF date + GPS location (with Chinese reverse geocoding) directly from raw image bytes.
    static func extract(from imageData: Data, assetIdentifier: String? = nil) async -> PhotoMetadata {
        var capturedDate: Date? = nil
        var coordinate: CLLocationCoordinate2D? = nil

        // 1. Parse EXIF / TIFF / GPS directly via ImageIO (works without full Photo Library permission)
        if let source = CGImageSourceCreateWithData(imageData as CFData, nil),
           let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] {

            if let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any],
               let dateStr = (exif[kCGImagePropertyExifDateTimeOriginal] as? String)
                ?? (exif[kCGImagePropertyExifDateTimeDigitized] as? String) {
                capturedDate = exifDateParser.date(from: dateStr)
            }

            if capturedDate == nil,
               let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any],
               let dateStr = tiff[kCGImagePropertyTIFFDateTime] as? String {
                capturedDate = exifDateParser.date(from: dateStr)
            }

            if let gps = props[kCGImagePropertyGPSDictionary] as? [CFString: Any],
               let lat = gps[kCGImagePropertyGPSLatitude] as? Double,
               let lon = gps[kCGImagePropertyGPSLongitude] as? Double {
                let latRef = (gps[kCGImagePropertyGPSLatitudeRef] as? String) ?? "N"
                let lonRef = (gps[kCGImagePropertyGPSLongitudeRef] as? String) ?? "E"
                let signedLat = latRef.uppercased() == "S" ? -abs(lat) : abs(lat)
                let signedLon = lonRef.uppercased() == "W" ? -abs(lon) : abs(lon)
                if CLLocationCoordinate2DIsValid(CLLocationCoordinate2D(latitude: signedLat, longitude: signedLon)) {
                    coordinate = CLLocationCoordinate2D(latitude: signedLat, longitude: signedLon)
                }
            }
        }

        // 2. Optional fallback via PHAsset when identifier is present and library access is authorized
        if (capturedDate == nil || coordinate == nil), let assetIdentifier {
            let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
            if status == .authorized || status == .limited {
                let result = PHAsset.fetchAssets(withLocalIdentifiers: [assetIdentifier], options: nil)
                if let asset = result.firstObject {
                    if capturedDate == nil {
                        capturedDate = asset.creationDate
                    }
                    if coordinate == nil, let loc = asset.location {
                        coordinate = loc.coordinate
                    }
                }
            }
        }

        var metadata = PhotoMetadata()
        metadata.assetIdentifier = assetIdentifier
        if let capturedDate {
            let formatter = AppLanguageSettings.currentLanguage.isEnglish ? englishDisplayFormatter : chineseDisplayFormatter
            metadata.captureDateText = formatter.string(from: capturedDate)
        }

        if let coordinate {
            metadata.latitude = coordinate.latitude
            metadata.longitude = coordinate.longitude
            metadata.locationText = await reverseGeocode(coordinate: coordinate)
        }

        return metadata
    }

    private static func reverseGeocode(coordinate: CLLocationCoordinate2D) async -> String? {
        let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        let geocoder = CLGeocoder()
        let isEn = AppLanguageSettings.currentLanguage.isEnglish
        do {
            let placemarks = try await geocoder.reverseGeocodeLocation(
                location,
                preferredLocale: Locale(identifier: isEn ? "en-US" : "zh-CN")
            )
            guard let place = placemarks.first else { return nil }

            var components: [String] = []
            if isEn {
                if let poi = place.areasOfInterest?.first ?? place.name, !poi.isEmpty {
                    components.append(poi)
                }
                if let city = place.locality, !city.isEmpty, !components.contains(city) {
                    components.append(city)
                }
                if let admin = place.administrativeArea, !admin.isEmpty, !components.contains(admin) {
                    components.append(admin)
                }
                let joined = components.joined(separator: ", ")
                return joined.isEmpty ? nil : joined
            } else {
                if let admin = place.administrativeArea, !admin.isEmpty {
                    components.append(admin)
                }
                if let city = place.locality, !city.isEmpty, city != place.administrativeArea {
                    components.append(city)
                }
                if let subLocality = place.subLocality, !subLocality.isEmpty {
                    components.append(subLocality)
                }
                if let poi = place.areasOfInterest?.first ?? place.name,
                   !poi.isEmpty,
                   !components.contains(poi) {
                    components.append(poi)
                }

                let joined = components.joined()
                return joined.isEmpty ? nil : joined
            }
        } catch {
            return nil
        }
    }
}
