import Foundation
import UIKit

/// Pure-Swift Office Open XML (.docx) generator with embedded original photos and elderly-friendly typography.
/// Produces a valid ZIP-based .docx archive compatible with Word, Apple Pages, WPS, QuickLook, and Google Docs.
enum DocxGenerator {

    struct ImagePayload {
        let jpegData: Data
        let pixelWidth: Int
        let pixelHeight: Int
    }

    /// Generates and writes a `.docx` diary file to `destinationURL`, returning the final URL.
    @discardableResult
    static func generateDocx(
        title: String,
        shootingTime: String,
        location: String,
        paragraphs: [String],
        images: [UIImage],
        destinationURL: URL
    ) throws -> URL {
        // Prepare original images with minimal modification (only downscale ultra-huge photos > 2048px to keep file reasonable while preserving exact aspect ratio)
        var imagePayloads: [ImagePayload] = []
        for img in images {
            let normalized = normalizeOrientationAndCapSize(img, maxPixelDimension: 2048)
            if let jpeg = normalized.jpegData(compressionQuality: 0.88) {
                let w = max(Int(normalized.size.width * normalized.scale), 1)
                let h = max(Int(normalized.size.height * normalized.scale), 1)
                imagePayloads.append(ImagePayload(jpegData: jpeg, pixelWidth: w, pixelHeight: h))
            }
        }

        var entries: [(path: String, data: Data)] = []

        // 1. [Content_Types].xml
        entries.append(("[Content_Types].xml", Data(contentTypesXML(hasImages: !imagePayloads.isEmpty).utf8)))

        // 2. _rels/.rels
        entries.append(("_rels/.rels", Data(rootRelsXML.utf8)))

        // 3. word/_rels/document.xml.rels
        entries.append(("word/_rels/document.xml.rels", Data(documentRelsXML(imageCount: imagePayloads.count).utf8)))

        // 4. word/styles.xml
        entries.append(("word/styles.xml", Data(stylesXML.utf8)))

        // 5. word/media/imageN.jpg
        for (idx, payload) in imagePayloads.enumerated() {
            entries.append(("word/media/image\(idx + 1).jpg", payload.jpegData))
        }

        // 6. word/document.xml
        let docXML = documentXML(
            title: title,
            shootingTime: shootingTime,
            location: location,
            paragraphs: paragraphs,
            images: imagePayloads
        )
        entries.append(("word/document.xml", Data(docXML.utf8)))

        let zipData = MinimalZipBuilder.buildArchive(entries: entries)
        let dir = destinationURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try zipData.write(to: destinationURL, options: .atomic)
        return destinationURL
    }

    static func sanitizedFilename(from title: String) -> String {
        let illegal = CharacterSet(charactersIn: "/\\:*?\"<>|\n\r\t")
        let cleaned = title
            .components(separatedBy: illegal)
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let collapsed = cleaned.replacingOccurrences(of: "  ", with: " ")
        return collapsed.isEmpty ? LBg("回忆日记", "Memoir Diary") : String(collapsed.prefix(60))
    }

    // MARK: - OOXML Parts

    private static func contentTypesXML(hasImages: Bool) -> String {
        let jpegDefault = hasImages
            ? "<Default Extension=\"jpg\" ContentType=\"image/jpeg\"/>"
            : ""
        return """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
          <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
          <Default Extension="xml" ContentType="application/xml"/>
          \(jpegDefault)
          <Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
          <Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>
        </Types>
        """
    }

    private static let rootRelsXML = """
    <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
    <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
      <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>
    </Relationships>
    """

    private static func documentRelsXML(imageCount: Int) -> String {
        var rels = """
          <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>
        """
        for idx in 1...max(imageCount, 0) where imageCount > 0 {
            rels += "\n  <Relationship Id=\"rId\(idx + 1)\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/image\" Target=\"media/image\(idx).jpg\"/>"
        }
        return """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
        \(rels)
        </Relationships>
        """
    }

    private static let stylesXML = """
    <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
    <w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
      <w:docDefaults>
        <w:rPrDefault>
          <w:rPr>
            <w:rFonts w:ascii="PingFang SC" w:hAnsi="PingFang SC" w:eastAsia="PingFang SC" w:cs="PingFang SC"/>
            <w:color w:val="1F2942"/>
            <w:sz w:val="28"/>
            <w:szCs w:val="28"/>
          </w:rPr>
        </w:rPrDefault>
        <w:pPrDefault>
          <w:pPr>
            <w:spacing w:after="200" w:line="380" w:lineRule="auto"/>
          </w:pPr>
        </w:pPrDefault>
      </w:docDefaults>
      <w:style w:type="paragraph" w:default="1" w:styleId="Normal">
        <w:name w:val="Normal"/>
      </w:style>
    </w:styles>
    """

    private static func documentXML(
        title: String,
        shootingTime: String,
        location: String,
        paragraphs: [String],
        images: [ImagePayload]
    ) -> String {
        var body = ""

        // Title paragraph (22pt bold warm sunset orange)
        body += """
        <w:p>
          <w:pPr>
            <w:jc w:val="center"/>
            <w:spacing w:before="120" w:after="160" w:line="340" w:lineRule="auto"/>
          </w:pPr>
          <w:r>
            <w:rPr>
              <w:rFonts w:ascii="PingFang SC" w:hAnsi="PingFang SC" w:eastAsia="PingFang SC"/>
              <w:b/>
              <w:color w:val="D96B27"/>
              <w:sz w:val="44"/>
              <w:szCs w:val="44"/>
            </w:rPr>
            <w:t xml:space="preserve">\(escapeXML(title))</w:t>
          </w:r>
        </w:p>
        """

        // Subtitle metadata line (Shooting time + Location)
        let isEn = AppLanguageSettings.currentLanguage.isEnglish
        var metaParts: [String] = []
        if !shootingTime.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            metaParts.append(isEn ? "Time: \(shootingTime)" : "拍摄时间：\(shootingTime)")
        }
        if !location.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            metaParts.append(isEn ? "Location: \(location)" : "地点：\(location)")
        }
        if !metaParts.isEmpty {
            body += """
            <w:p>
              <w:pPr>
                <w:jc w:val="center"/>
                <w:spacing w:after="260" w:line="300" w:lineRule="auto"/>
                <w:pBdr>
                  <w:bottom w:val="single" w:sz="6" w:space="12" w:color="E5D8C8"/>
                </w:pBdr>
              </w:pPr>
              <w:r>
                <w:rPr>
                  <w:rFonts w:ascii="PingFang SC" w:hAnsi="PingFang SC" w:eastAsia="PingFang SC"/>
                  <w:color w:val="70788A"/>
                  <w:sz w:val="22"/>
                  <w:szCs w:val="22"/>
                </w:rPr>
                <w:t xml:space="preserve">\(escapeXML(metaParts.joined(separator: "  ·  ")))</w:t>
              </w:r>
            </w:p>
            """
        }

        // Embedded Original Photos (exact aspect ratio preserved, centered)
        // Page content width ~ 5.8 inches (5,303,520 EMU), max height ~ 5.2 inches (4,754,880 EMU)
        let maxWidthEMU: Double = 5_303_520
        let maxHeightEMU: Double = 4_754_880

        for (idx, img) in images.enumerated() {
            let aspect = Double(img.pixelWidth) / Double(max(img.pixelHeight, 1))
            var cx = maxWidthEMU
            var cy = cx / max(aspect, 0.1)
            if cy > maxHeightEMU {
                cy = maxHeightEMU
                cx = cy * aspect
            }
            let cxInt = max(Int64(cx.rounded()), 914_400)
            let cyInt = max(Int64(cy.rounded()), 914_400)
            let relID = "rId\(idx + 2)"
            let docPrId = idx + 1

            body += """
            <w:p>
              <w:pPr>
                <w:jc w:val="center"/>
                <w:spacing w:before="140" w:after="220"/>
              </w:pPr>
              <w:r>
                <w:drawing>
                  <wp:inline distT="0" distB="0" distL="0" distR="0"
                    xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing">
                    <wp:extent cx="\(cxInt)" cy="\(cyInt)"/>
                    <wp:effectExtent l="0" t="0" r="0" b="0"/>
                    <wp:docPr id="\(docPrId)" name="Photo \(docPrId)"/>
                    <wp:cNvGraphicFramePr>
                      <a:graphicFrameLocks xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" noChangeAspect="1"/>
                    </wp:cNvGraphicFramePr>
                    <a:graphic xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main">
                      <a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/picture">
                        <pic:pic xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture">
                          <pic:nvPicPr>
                            <pic:cNvPr id="\(docPrId)" name="image\(docPrId).jpg"/>
                            <pic:cNvPicPr/>
                          </pic:nvPicPr>
                          <pic:blipFill>
                            <a:blip r:embed="\(relID)"/>
                            <a:stretch><a:fillRect/></a:stretch>
                          </pic:blipFill>
                          <pic:spPr>
                            <a:xfrm>
                              <a:off x="0" y="0"/>
                              <a:ext cx="\(cxInt)" cy="\(cyInt)"/>
                            </a:xfrm>
                            <a:prstGeom prst="rect"><a:avLst/></a:prstGeom>
                          </pic:spPr>
                        </pic:pic>
                      </a:graphicData>
                    </a:graphic>
                  </wp:inline>
                </w:drawing>
              </w:r>
            </w:p>
            """
        }

        // Memoir Body Paragraphs (14pt = 28 half-points, comfortable 1.6x line spacing & first-line indent)
        for paragraph in paragraphs {
            let trimmed = paragraph.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            body += """
            <w:p>
              <w:pPr>
                <w:ind w:firstLine="560"/>
                <w:spacing w:before="80" w:after="200" w:line="420" w:lineRule="auto"/>
              </w:pPr>
              <w:r>
                <w:rPr>
                  <w:rFonts w:ascii="PingFang SC" w:hAnsi="PingFang SC" w:eastAsia="PingFang SC"/>
                  <w:color w:val="1F2942"/>
                  <w:sz w:val="28"/>
                  <w:szCs w:val="28"/>
                </w:rPr>
                <w:t xml:space="preserve">\(escapeXML(trimmed))</w:t>
              </w:r>
            </w:p>
            """
        }

        // Warm Footer Signature
        let footerSignature = LBg("—— 由「VoxFrame」整理珍藏", "— Curated with VoxFrame")
        body += """
        <w:p>
          <w:pPr>
            <w:jc w:val="right"/>
            <w:spacing w:before="320" w:after="80"/>
          </w:pPr>
          <w:r>
            <w:rPr>
              <w:rFonts w:ascii="PingFang SC" w:hAnsi="PingFang SC" w:eastAsia="PingFang SC"/>
              <w:color w:val="999EA8"/>
              <w:sz w:val="20"/>
              <w:szCs w:val="20"/>
            </w:rPr>
            <w:t xml:space="preserve">\(escapeXML(footerSignature))</w:t>
          </w:r>
        </w:p>
        """

        return """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"
                    xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
          <w:body>
            \(body)
            <w:sectPr>
              <w:pgSz w:w="11906" w:h="16838"/>
              <w:pgMar w:top="1440" w:right="1440" w:bottom="1440" w:left="1440" w:header="720" w:footer="720" w:gutter="0"/>
            </w:sectPr>
          </w:body>
        </w:document>
        """
    }

    private static func escapeXML(_ string: String) -> String {
        string
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }

    /// Fixes EXIF orientation so photos never appear rotated sideways in Word, keeping original aspect ratio intact.
    private static func normalizeOrientationAndCapSize(_ image: UIImage, maxPixelDimension: CGFloat) -> UIImage {
        let pixelW = image.size.width * image.scale
        let pixelH = image.size.height * image.scale
        let longest = max(pixelW, pixelH)
        let scaleFactor = longest > maxPixelDimension && longest > 0 ? (maxPixelDimension / longest) : 1.0
        let targetSize = CGSize(width: floor(pixelW * scaleFactor), height: floor(pixelH * scaleFactor))

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
    }
}

// MARK: - Minimal Pure-Swift ZIP Archive Builder (STORE + IEEE CRC-32)

private enum MinimalZipBuilder {

    static func buildArchive(entries: [(path: String, data: Data)]) -> Data {
        var archive = Data()
        var centralDirectory = Data()

        let (dosTime, dosDate) = currentDOSTimeAndDate()

        for entry in entries {
            let nameData = Data(entry.path.utf8)
            let payload = entry.data
            let crc = crc32(payload)
            let size = UInt32(payload.count)
            let localHeaderOffset = UInt32(archive.count)

            // Local File Header
            archive.appendLE(UInt32(0x04034b50)) // signature
            archive.appendLE(UInt16(20))         // version needed to extract (2.0)
            archive.appendLE(UInt16(0x0800))     // UTF-8 filename flag
            archive.appendLE(UInt16(0))          // compression method: 0 = STORE
            archive.appendLE(dosTime)
            archive.appendLE(dosDate)
            archive.appendLE(crc)
            archive.appendLE(size)               // compressed size
            archive.appendLE(size)               // uncompressed size
            archive.appendLE(UInt16(nameData.count))
            archive.appendLE(UInt16(0))          // extra field length
            archive.append(nameData)
            archive.append(payload)

            // Central Directory File Header
            centralDirectory.appendLE(UInt32(0x02014b50)) // signature
            centralDirectory.appendLE(UInt16(20))         // version made by
            centralDirectory.appendLE(UInt16(20))         // version needed
            centralDirectory.appendLE(UInt16(0x0800))     // UTF-8 flag
            centralDirectory.appendLE(UInt16(0))          // method: STORE
            centralDirectory.appendLE(dosTime)
            centralDirectory.appendLE(dosDate)
            centralDirectory.appendLE(crc)
            centralDirectory.appendLE(size)
            centralDirectory.appendLE(size)
            centralDirectory.appendLE(UInt16(nameData.count))
            centralDirectory.appendLE(UInt16(0))          // extra length
            centralDirectory.appendLE(UInt16(0))          // comment length
            centralDirectory.appendLE(UInt16(0))          // disk number start
            centralDirectory.appendLE(UInt16(0))          // internal attributes
            centralDirectory.appendLE(UInt32(0))          // external attributes
            centralDirectory.appendLE(localHeaderOffset)
            centralDirectory.append(nameData)
        }

        let centralDirOffset = UInt32(archive.count)
        let centralDirSize = UInt32(centralDirectory.count)
        let entryCount = UInt16(entries.count)

        archive.append(centralDirectory)

        // End of Central Directory Record
        archive.appendLE(UInt32(0x06054b50))
        archive.appendLE(UInt16(0))          // disk number
        archive.appendLE(UInt16(0))          // start disk
        archive.appendLE(entryCount)
        archive.appendLE(entryCount)
        archive.appendLE(centralDirSize)
        archive.appendLE(centralDirOffset)
        archive.appendLE(UInt16(0))          // archive comment length

        return archive
    }

    private static let crcTable: [UInt32] = {
        (0..<256).map { i -> UInt32 in
            var c = UInt32(i)
            for _ in 0..<8 {
                c = (c & 1) != 0 ? (0xEDB88320 ^ (c >> 1)) : (c >> 1)
            }
            return c
        }
    }()

    private static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFFFFFF
        for byte in data {
            let idx = Int((crc ^ UInt32(byte)) & 0xFF)
            crc = crcTable[idx] ^ (crc >> 8)
        }
        return crc ^ 0xFFFFFFFF
    }

    private static func currentDOSTimeAndDate() -> (UInt16, UInt16) {
        let cal = Calendar(identifier: .gregorian)
        let comps = cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: Date())
        let year = max((comps.year ?? 2026) - 1980, 0)
        let month = comps.month ?? 1
        let day = comps.day ?? 1
        let hour = comps.hour ?? 0
        let minute = comps.minute ?? 0
        let second = (comps.second ?? 0) / 2

        let dosTime = UInt16((hour << 11) | (minute << 5) | second)
        let dosDate = UInt16((year << 9) | (month << 5) | day)
        return (dosTime, dosDate)
    }
}

private extension Data {
    mutating func appendLE(_ value: UInt16) {
        var v = value.littleEndian
        Swift.withUnsafeBytes(of: &v) { append(contentsOf: $0) }
    }

    mutating func appendLE(_ value: UInt32) {
        var v = value.littleEndian
        Swift.withUnsafeBytes(of: &v) { append(contentsOf: $0) }
    }
}
