import Foundation
import UIKit

/// Generates a refined, warm, editorial keepsake PDF (`.pdf`) for an elderly memoir diary,
/// featuring cream paper styling, corner ornaments, interleaved Polaroid-framed photos,
/// large readable Chinese typography, automatic pagination, and a keepsake seal footer.
enum PDFDiaryGenerator {

    // A4 page size in points (72 dpi)
    private static let pageWidth: CGFloat = 595.2
    private static let pageHeight: CGFloat = 841.8
    private static let pageRect = CGRect(x: 0, y: 0, width: pageWidth, height: pageHeight)

    private static let marginX: CGFloat = 50
    private static let marginTop: CGFloat = 54
    private static let marginBottom: CGFloat = 56
    private static var contentWidth: CGFloat { pageWidth - marginX * 2 }
    private static var maxContentY: CGFloat { pageHeight - marginBottom - 18 }

    // Warm Keepsake Palette
    private static let paperBackground = UIColor(red: 0.986, green: 0.976, blue: 0.958, alpha: 1.0)
    private static let frameBorderColor = UIColor(red: 0.85, green: 0.79, blue: 0.71, alpha: 0.85)
    private static let accentColor = UIColor(red: 0.82, green: 0.39, blue: 0.17, alpha: 1.0)
    private static let accentSoftFill = UIColor(red: 0.84, green: 0.41, blue: 0.18, alpha: 0.10)
    private static let primaryInk = UIColor(red: 0.14, green: 0.16, blue: 0.21, alpha: 1.0)
    private static let secondaryInk = UIColor(red: 0.46, green: 0.45, blue: 0.47, alpha: 1.0)
    private static let dividerColor = UIColor(red: 0.82, green: 0.76, blue: 0.68, alpha: 0.75)

    @discardableResult
    static func generatePDF(
        title: String,
        shootingTime: String,
        location: String,
        paragraphs: [String],
        images: [UIImage],
        destinationURL: URL
    ) throws -> URL {
        let normalizedImages = images.map { normalizeOrientationAndCapSize($0, maxPixelDimension: 1800) }
        let cleanParagraphs = paragraphs
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        let metaData: [String: Any] = [
            kCGPDFContextCreator as String: "VoxFrame",
            kCGPDFContextTitle as String: title,
            kCGPDFContextAuthor as String: LBg("VoxFrame 回忆录", "VoxFrame Memoirs")
        ]

        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = metaData
        let renderer = UIGraphicsPDFRenderer(bounds: pageRect, format: format)

        let pdfData = renderer.pdfData { ctx in
            var pageNumber = 0
            var cursorY: CGFloat = marginTop

            func startNewPage() {
                pageNumber += 1
                ctx.beginPage()
                drawPageCanvas(cgContext: ctx.cgContext, pageNumber: pageNumber)
                cursorY = marginTop + 12
            }

            func ensureSpace(_ requiredHeight: CGFloat) {
                if cursorY + requiredHeight > maxContentY {
                    startNewPage()
                }
            }

            // Begin Page 1
            startNewPage()

            // 1. Editorial Header Eyebrow
            cursorY = drawHeaderEyebrow(at: cursorY)

            // 2. Title + Metadata Stamp + Decorative Divider
            cursorY = drawTitleBlock(
                title: title,
                shootingTime: shootingTime,
                location: location,
                at: cursorY,
                cgContext: ctx.cgContext
            )

            // 3. Interleave Photos and Narrative Paragraphs for Magazine / Keepsake Rhythm
            // Hero photo (#0) goes right below the title if present
            var nextPhotoIndex = 0
            if !normalizedImages.isEmpty {
                let heroImg = normalizedImages[0]
                let frameHeight = measureSinglePhotoFrameHeight(image: heroImg, maxWidth: contentWidth, maxPhotoHeight: 280)
                ensureSpace(frameHeight + 16)
                cursorY = drawFramedPhoto(
                    image: heroImg,
                    caption: normalizedImages.count > 1
                        ? LBg(
                            "珍藏影像 · 01 / \(String(format: "%02d", normalizedImages.count))",
                            "Keepsake Photo · 01 / \(String(format: "%02d", normalizedImages.count))"
                        )
                        : LBg("珍藏影像", "Keepsake Photo"),
                    maxWidth: contentWidth,
                    maxPhotoHeight: 280,
                    at: cursorY,
                    cgContext: ctx.cgContext
                )
                cursorY += 18
                nextPhotoIndex = 1
            }

            // Interleave remaining photos after paragraphs
            for (pIdx, paragraph) in cleanParagraphs.enumerated() {
                cursorY = drawParagraph(
                    paragraph,
                    isOpening: pIdx == 0,
                    cursorY: cursorY,
                    startNewPage: startNewPage,
                    cgContext: ctx.cgContext
                )
                cursorY += 14

                // Place 1 interleaved photo after paragraph 0 and after paragraph 2 (if available)
                let shouldInsertPhoto = (pIdx == 0 || pIdx == 2) && nextPhotoIndex < normalizedImages.count
                if shouldInsertPhoto {
                    let img = normalizedImages[nextPhotoIndex]
                    let frameHeight = measureSinglePhotoFrameHeight(image: img, maxWidth: contentWidth * 0.90, maxPhotoHeight: 250)
                    ensureSpace(frameHeight + 18)
                    let caption = LBg(
                        "珍藏影像 · \(String(format: "%02d", nextPhotoIndex + 1)) / \(String(format: "%02d", normalizedImages.count))",
                        "Keepsake Photo · \(String(format: "%02d", nextPhotoIndex + 1)) / \(String(format: "%02d", normalizedImages.count))"
                    )
                    cursorY = drawFramedPhoto(
                        image: img,
                        caption: caption,
                        maxWidth: contentWidth * 0.90,
                        maxPhotoHeight: 250,
                        at: cursorY,
                        cgContext: ctx.cgContext
                    )
                    cursorY += 18
                    nextPhotoIndex += 1
                }
            }

            // Draw any remaining photos in a clean 2-column Polaroid gallery grid
            while nextPhotoIndex < normalizedImages.count {
                let remaining = normalizedImages.count - nextPhotoIndex
                if remaining == 1 {
                    let img = normalizedImages[nextPhotoIndex]
                    let frameHeight = measureSinglePhotoFrameHeight(image: img, maxWidth: contentWidth * 0.90, maxPhotoHeight: 250)
                    ensureSpace(frameHeight + 18)
                    let caption = LBg(
                        "珍藏影像 · \(String(format: "%02d", nextPhotoIndex + 1)) / \(String(format: "%02d", normalizedImages.count))",
                        "Keepsake Photo · \(String(format: "%02d", nextPhotoIndex + 1)) / \(String(format: "%02d", normalizedImages.count))"
                    )
                    cursorY = drawFramedPhoto(
                        image: img,
                        caption: caption,
                        maxWidth: contentWidth * 0.90,
                        maxPhotoHeight: 250,
                        at: cursorY,
                        cgContext: ctx.cgContext
                    )
                    cursorY += 18
                    nextPhotoIndex += 1
                } else {
                    let leftImg = normalizedImages[nextPhotoIndex]
                    let rightImg = normalizedImages[nextPhotoIndex + 1]
                    let pairHeight: CGFloat = 196
                    ensureSpace(pairHeight + 18)
                    cursorY = drawPhotoPairRow(
                        left: leftImg,
                        right: rightImg,
                        leftIndex: nextPhotoIndex + 1,
                        rightIndex: nextPhotoIndex + 2,
                        totalCount: normalizedImages.count,
                        at: cursorY,
                        cgContext: ctx.cgContext
                    )
                    cursorY += 18
                    nextPhotoIndex += 2
                }
            }

            // 4. Keepsake Footer Seal
            ensureSpace(64)
            drawKeepsakeColophon(at: cursorY + 8, cgContext: ctx.cgContext)
        }

        let dir = destinationURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try pdfData.write(to: destinationURL, options: .atomic)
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

    // MARK: - Page Canvas & Ornaments

    private static func drawPageCanvas(cgContext: CGContext, pageNumber: Int) {
        cgContext.saveGState()

        // Warm cream paper fill
        paperBackground.setFill()
        cgContext.fill(pageRect)

        // Outer delicate border
        let outerFrame = pageRect.insetBy(dx: 24, dy: 24)
        let outerPath = UIBezierPath(roundedRect: outerFrame, cornerRadius: 8)
        frameBorderColor.setStroke()
        outerPath.lineWidth = 0.8
        outerPath.stroke()

        // Inner subtle hairline
        let innerFrame = pageRect.insetBy(dx: 29, dy: 29)
        let innerPath = UIBezierPath(roundedRect: innerFrame, cornerRadius: 5)
        frameBorderColor.withAlphaComponent(0.45).setStroke()
        innerPath.lineWidth = 0.5
        innerPath.stroke()

        // Four subtle terracotta L-corner ornaments
        drawCornerOrnaments(in: outerFrame.insetBy(dx: 6, dy: 6), cgContext: cgContext)

        // Subtle footer page number
        let pageLabel = LBg("— 第 \(pageNumber) 页 —", "— Page \(pageNumber) —") as NSString
        let pageAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont(name: "PingFangSC-Regular", size: 9.5) ?? UIFont.systemFont(ofSize: 9.5),
            .foregroundColor: secondaryInk.withAlphaComponent(0.7)
        ]
        let labelSize = pageLabel.size(withAttributes: pageAttrs)
        pageLabel.draw(
            at: CGPoint(x: (pageWidth - labelSize.width) / 2, y: pageHeight - 40),
            withAttributes: pageAttrs
        )

        cgContext.restoreGState()
    }

    private static func drawCornerOrnaments(in rect: CGRect, cgContext: CGContext) {
        let arm: CGFloat = 11
        cgContext.saveGState()
        accentColor.withAlphaComponent(0.55).setStroke()
        cgContext.setLineWidth(1.3)
        cgContext.setLineCap(.round)

        // Top-left
        cgContext.move(to: CGPoint(x: rect.minX, y: rect.minY + arm))
        cgContext.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
        cgContext.addLine(to: CGPoint(x: rect.minX + arm, y: rect.minY))

        // Top-right
        cgContext.move(to: CGPoint(x: rect.maxX - arm, y: rect.minY))
        cgContext.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        cgContext.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + arm))

        // Bottom-left
        cgContext.move(to: CGPoint(x: rect.minX, y: rect.maxY - arm))
        cgContext.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        cgContext.addLine(to: CGPoint(x: rect.minX + arm, y: rect.maxY))

        // Bottom-right
        cgContext.move(to: CGPoint(x: rect.maxX - arm, y: rect.maxY))
        cgContext.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        cgContext.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - arm))

        cgContext.strokePath()
        cgContext.restoreGState()
    }

    // MARK: - Editorial Header & Title

    private static func drawHeaderEyebrow(at y: CGFloat) -> CGFloat {
        let eyebrow = LBg("✦  光 阴 手 记  ·  珍 藏 回 忆  ✦", "✦  TIMELESS NOTES  ·  CHERISHED MEMORY  ✦") as NSString
        let attrs: [NSAttributedString.Key: Any] = [
            .font: UIFont(name: "PingFangSC-Medium", size: 10.5) ?? UIFont.systemFont(ofSize: 10.5, weight: .medium),
            .foregroundColor: accentColor.withAlphaComponent(0.85)
        ]
        let size = eyebrow.size(withAttributes: attrs)
        eyebrow.draw(at: CGPoint(x: (pageWidth - size.width) / 2, y: y), withAttributes: attrs)
        return y + size.height + 12
    }

    private static func drawTitleBlock(
        title: String,
        shootingTime: String,
        location: String,
        at startY: CGFloat,
        cgContext: CGContext
    ) -> CGFloat {
        var y = startY

        let titleStyle = NSMutableParagraphStyle()
        titleStyle.alignment = .center
        titleStyle.lineSpacing = 5

        let titleFont = UIFont(name: "PingFangSC-Semibold", size: 23) ?? UIFont.boldSystemFont(ofSize: 23)
        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: titleFont,
            .foregroundColor: primaryInk,
            .paragraphStyle: titleStyle
        ]
        let titleNS = title as NSString
        let titleBox = titleNS.boundingRect(
            with: CGSize(width: contentWidth, height: 120),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: titleAttrs,
            context: nil
        )
        titleNS.draw(
            in: CGRect(x: marginX, y: y, width: contentWidth, height: ceil(titleBox.height)),
            withAttributes: titleAttrs
        )
        y += ceil(titleBox.height) + 10

        // Metadata badge pill (Shooting Time & Location)
        var metaParts: [String] = []
        let cleanTime = shootingTime.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanLoc = location.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanTime.isEmpty { metaParts.append(cleanTime) }
        if !cleanLoc.isEmpty { metaParts.append(cleanLoc) }

        if !metaParts.isEmpty {
            let metaText = metaParts.joined(separator: "  ·  ") as NSString
            let metaAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont(name: "PingFangSC-Medium", size: 11.5) ?? UIFont.systemFont(ofSize: 11.5, weight: .medium),
                .foregroundColor: accentColor
            ]
            let metaSize = metaText.size(withAttributes: metaAttrs)
            let pillWidth = min(contentWidth, metaSize.width + 26)
            let pillHeight = metaSize.height + 10
            let pillRect = CGRect(
                x: (pageWidth - pillWidth) / 2,
                y: y,
                width: pillWidth,
                height: pillHeight
            )

            cgContext.saveGState()
            let pillPath = UIBezierPath(roundedRect: pillRect, cornerRadius: pillHeight / 2)
            accentSoftFill.setFill()
            pillPath.fill()
            accentColor.withAlphaComponent(0.25).setStroke()
            pillPath.lineWidth = 0.7
            pillPath.stroke()
            cgContext.restoreGState()

            metaText.draw(
                at: CGPoint(x: pillRect.midX - metaSize.width / 2, y: pillRect.midY - metaSize.height / 2),
                withAttributes: metaAttrs
            )
            y += pillHeight + 14
        } else {
            y += 6
        }

        // Ornamental centered hairline divider
        cgContext.saveGState()
        let lineY = y + 5
        dividerColor.setStroke()
        cgContext.setLineWidth(0.7)
        cgContext.move(to: CGPoint(x: marginX + 24, y: lineY))
        cgContext.addLine(to: CGPoint(x: pageWidth / 2 - 18, y: lineY))
        cgContext.move(to: CGPoint(x: pageWidth / 2 + 18, y: lineY))
        cgContext.addLine(to: CGPoint(x: pageWidth - marginX - 24, y: lineY))
        cgContext.strokePath()

        let diamond = "◆" as NSString
        let dAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 8),
            .foregroundColor: accentColor.withAlphaComponent(0.75)
        ]
        let dSize = diamond.size(withAttributes: dAttrs)
        diamond.draw(
            at: CGPoint(x: pageWidth / 2 - dSize.width / 2, y: lineY - dSize.height / 2),
            withAttributes: dAttrs
        )
        cgContext.restoreGState()

        return y + 22
    }

    // MARK: - Polaroid / Editorial Framed Photos

    private static func measureSinglePhotoFrameHeight(
        image: UIImage,
        maxWidth: CGFloat,
        maxPhotoHeight: CGFloat
    ) -> CGFloat {
        let matPad: CGFloat = 10
        let bottomCaptionSpace: CGFloat = 26
        let innerMaxW = maxWidth - matPad * 2
        let aspect = image.size.width / max(image.size.height, 1)
        let drawW = innerMaxW
        var drawH = drawW / max(aspect, 0.25)
        if drawH > maxPhotoHeight {
            drawH = maxPhotoHeight
        }
        return drawH + matPad + bottomCaptionSpace
    }

    private static func drawFramedPhoto(
        image: UIImage,
        caption: String,
        maxWidth: CGFloat,
        maxPhotoHeight: CGFloat,
        at startY: CGFloat,
        cgContext: CGContext
    ) -> CGFloat {
        let matPad: CGFloat = 10
        let bottomCaptionSpace: CGFloat = 26
        let innerMaxW = maxWidth - matPad * 2
        let aspect = image.size.width / max(image.size.height, 1)

        var drawW = innerMaxW
        var drawH = drawW / max(aspect, 0.25)
        if drawH > maxPhotoHeight {
            drawH = maxPhotoHeight
            drawW = min(innerMaxW, drawH * aspect)
        }

        let cardW = drawW + matPad * 2
        let cardH = drawH + matPad + bottomCaptionSpace
        let cardRect = CGRect(x: (pageWidth - cardW) / 2, y: startY, width: cardW, height: cardH)

        // Crisp Polaroid paper card with soft shadow
        cgContext.saveGState()
        cgContext.setShadow(
            offset: CGSize(width: 0, height: 3),
            blur: 8,
            color: UIColor.black.withAlphaComponent(0.10).cgColor
        )
        let cardPath = UIBezierPath(roundedRect: cardRect, cornerRadius: 8)
        UIColor.white.setFill()
        cardPath.fill()
        cgContext.restoreGState()

        frameBorderColor.withAlphaComponent(0.55).setStroke()
        cardPath.lineWidth = 0.7
        cardPath.stroke()

        // Clipped rounded image
        let imageRect = CGRect(
            x: cardRect.minX + matPad,
            y: cardRect.minY + matPad,
            width: drawW,
            height: drawH
        )
        cgContext.saveGState()
        let imgClip = UIBezierPath(roundedRect: imageRect, cornerRadius: 4)
        imgClip.addClip()
        image.draw(in: imageRect)
        cgContext.restoreGState()

        // Subtle caption in bottom mat strip
        let capNS = caption as NSString
        let capAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont(name: "PingFangSC-Regular", size: 9.5) ?? UIFont.systemFont(ofSize: 9.5),
            .foregroundColor: secondaryInk.withAlphaComponent(0.8)
        ]
        let capSize = capNS.size(withAttributes: capAttrs)
        capNS.draw(
            at: CGPoint(
                x: cardRect.maxX - matPad - capSize.width,
                y: imageRect.maxY + (bottomCaptionSpace - capSize.height) / 2
            ),
            withAttributes: capAttrs
        )

        return cardRect.maxY
    }

    private static func drawPhotoPairRow(
        left: UIImage,
        right: UIImage,
        leftIndex: Int,
        rightIndex: Int,
        totalCount: Int,
        at startY: CGFloat,
        cgContext: CGContext
    ) -> CGFloat {
        let spacing: CGFloat = 14
        let cardW = (contentWidth - spacing) / 2
        let matPad: CGFloat = 8
        let bottomSpace: CGFloat = 22
        let photoW = cardW - matPad * 2
        let photoH: CGFloat = 158
        let cardH = photoH + matPad + bottomSpace

        let pairs: [(UIImage, Int, CGFloat)] = [
            (left, leftIndex, marginX),
            (right, rightIndex, marginX + cardW + spacing)
        ]

        for (img, idx, originX) in pairs {
            let cardRect = CGRect(x: originX, y: startY, width: cardW, height: cardH)
            cgContext.saveGState()
            cgContext.setShadow(
                offset: CGSize(width: 0, height: 2),
                blur: 6,
                color: UIColor.black.withAlphaComponent(0.09).cgColor
            )
            let cardPath = UIBezierPath(roundedRect: cardRect, cornerRadius: 7)
            UIColor.white.setFill()
            cardPath.fill()
            cgContext.restoreGState()

            frameBorderColor.withAlphaComponent(0.55).setStroke()
            cardPath.lineWidth = 0.65
            cardPath.stroke()

            let imageRect = CGRect(x: originX + matPad, y: startY + matPad, width: photoW, height: photoH)
            cgContext.saveGState()
            UIBezierPath(roundedRect: imageRect, cornerRadius: 4).addClip()
            drawAspectFill(image: img, in: imageRect)
            cgContext.restoreGState()

            let cap = LBg(
                "珍藏影像 · \(String(format: "%02d", idx)) / \(String(format: "%02d", totalCount))",
                "Photo · \(String(format: "%02d", idx)) / \(String(format: "%02d", totalCount))"
            ) as NSString
            let capAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont(name: "PingFangSC-Regular", size: 8.5) ?? UIFont.systemFont(ofSize: 8.5),
                .foregroundColor: secondaryInk.withAlphaComponent(0.75)
            ]
            let capSize = cap.size(withAttributes: capAttrs)
            cap.draw(
                at: CGPoint(
                    x: cardRect.maxX - matPad - capSize.width,
                    y: imageRect.maxY + (bottomSpace - capSize.height) / 2
                ),
                withAttributes: capAttrs
            )
        }

        return startY + cardH
    }

    private static func drawAspectFill(image: UIImage, in rect: CGRect) {
        let imgAspect = image.size.width / max(image.size.height, 1)
        let rectAspect = rect.width / max(rect.height, 1)
        var drawRect = rect
        if imgAspect > rectAspect {
            let scaledW = rect.height * imgAspect
            drawRect = CGRect(x: rect.minX - (scaledW - rect.width) / 2, y: rect.minY, width: scaledW, height: rect.height)
        } else {
            let scaledH = rect.width / max(imgAspect, 0.01)
            drawRect = CGRect(x: rect.minX, y: rect.minY - (scaledH - rect.height) / 2, width: rect.width, height: scaledH)
        }
        image.draw(in: drawRect)
    }

    // MARK: - Editorial Body Paragraphs

    private static func drawParagraph(
        _ text: String,
        isOpening: Bool,
        cursorY: CGFloat,
        startNewPage: () -> Void,
        cgContext: CGContext
    ) -> CGFloat {
        var y = cursorY
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 8.5
        style.firstLineHeadIndent = text.containsCJK ? 27 : 0
        style.alignment = text.containsCJK ? .justified : .left

        let font = UIFont(name: "PingFangSC-Regular", size: 13.8) ?? UIFont.systemFont(ofSize: 13.8)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: primaryInk,
            .paragraphStyle: style
        ]

        let drawX = isOpening ? marginX + 12 : marginX
        let drawWidth = isOpening ? contentWidth - 12 : contentWidth

        let nsText = text as NSString
        let bounding = nsText.boundingRect(
            with: CGSize(width: drawWidth, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: attrs,
            context: nil
        )
        let neededH = ceil(bounding.height)

        if y + neededH > maxContentY {
            startNewPage()
            y = marginTop + 12
        }

        // Subtle terracotta vertical accent bar beside the opening paragraph
        if isOpening {
            cgContext.saveGState()
            let barRect = CGRect(x: marginX, y: y + 3, width: 3.0, height: max(neededH - 6, 16))
            let barPath = UIBezierPath(roundedRect: barRect, cornerRadius: 1.5)
            accentColor.withAlphaComponent(0.65).setFill()
            barPath.fill()
            cgContext.restoreGState()
        }

        nsText.draw(
            in: CGRect(x: drawX, y: y, width: drawWidth, height: neededH),
            withAttributes: attrs
        )

        return y + neededH
    }

    // MARK: - Keepsake Footer Seal

    private static func drawKeepsakeColophon(at startY: CGFloat, cgContext: CGContext) {
        cgContext.saveGState()

        // Delicate top rule
        dividerColor.withAlphaComponent(0.6).setStroke()
        cgContext.setLineWidth(0.6)
        cgContext.move(to: CGPoint(x: marginX, y: startY))
        cgContext.addLine(to: CGPoint(x: pageWidth - marginX, y: startY))
        cgContext.strokePath()

        let sealSize: CGFloat = 24
        let sealRect = CGRect(x: pageWidth - marginX - sealSize, y: startY + 12, width: sealSize, height: sealSize)
        let sealPath = UIBezierPath(roundedRect: sealRect, cornerRadius: 4)
        accentColor.setFill()
        sealPath.fill()

        let sealChar = LBg("珍", "V") as NSString
        let sealAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont(name: "PingFangSC-Semibold", size: 12.5) ?? UIFont.boldSystemFont(ofSize: 12.5),
            .foregroundColor: UIColor.white
        ]
        let scSize = sealChar.size(withAttributes: sealAttrs)
        sealChar.draw(
            at: CGPoint(x: sealRect.midX - scSize.width / 2, y: sealRect.midY - scSize.height / 2),
            withAttributes: sealAttrs
        )

        let signText = LBg(
            "由「VoxFrame」整理珍藏  ·  留住每一刻温暖光阴",
            "Curated with VoxFrame  ·  Keeping every warm moment"
        ) as NSString
        let signAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont(name: "PingFangSC-Regular", size: 10) ?? UIFont.systemFont(ofSize: 10),
            .foregroundColor: secondaryInk.withAlphaComponent(0.85)
        ]
        let signSize = signText.size(withAttributes: signAttrs)
        signText.draw(
            at: CGPoint(x: sealRect.minX - 10 - signSize.width, y: sealRect.midY - signSize.height / 2),
            withAttributes: signAttrs
        )

        cgContext.restoreGState()
    }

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
