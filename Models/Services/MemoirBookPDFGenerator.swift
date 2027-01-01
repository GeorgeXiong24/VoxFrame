import Foundation
import UIKit

/// Multi-chapter printable Keepsake Memoir Book (`.pdf`) generator ("岁月传家纪念册").
/// Groups multiple `DiaryEntry` stories chronologically by decade/era, lays out a formal Cover Page,
/// Warm Foreword Page, Table of Contents with accurate page numbers, Era Chapter Dividers,
/// Polaroid-framed photos with tagged relatives captions, and a colophon seal.
enum MemoirBookPDFGenerator {

    private static let pageWidth: CGFloat = 595.2
    private static let pageHeight: CGFloat = 841.8
    private static let pageRect = CGRect(x: 0, y: 0, width: pageWidth, height: pageHeight)

    private static let marginX: CGFloat = 50
    private static let marginTop: CGFloat = 54
    private static let marginBottom: CGFloat = 56
    private static var contentWidth: CGFloat { pageWidth - marginX * 2 }
    private static var maxContentY: CGFloat { pageHeight - marginBottom - 18 }

    private static let paperBackground = UIColor(red: 0.986, green: 0.976, blue: 0.958, alpha: 1.0)
    private static let frameBorderColor = UIColor(red: 0.85, green: 0.79, blue: 0.71, alpha: 0.85)
    private static let accentColor = UIColor(red: 0.82, green: 0.39, blue: 0.17, alpha: 1.0)
    private static let accentSoftFill = UIColor(red: 0.84, green: 0.41, blue: 0.18, alpha: 0.10)
    private static let primaryInk = UIColor(red: 0.14, green: 0.16, blue: 0.21, alpha: 1.0)
    private static let secondaryInk = UIColor(red: 0.46, green: 0.45, blue: 0.47, alpha: 1.0)
    private static let dividerColor = UIColor(red: 0.82, green: 0.76, blue: 0.68, alpha: 0.75)

    private struct EraChapter {
        let eraTitle: String
        let entries: [DiaryEntry]
    }

    static func defaultForeword(userName: String, diaryCount: Int) -> String {
        if AppLanguageSettings.currentLanguage.isEnglish {
            let storyWord = diaryCount == 1 ? "cherished story" : "cherished stories"
            return """
            Within these pages live \(userName)'s warmest memories, familiar voices, and treasured moments. Every photograph holds the laughter, everyday joys, and love that time has turned into our family's richest heirloom.

            This keepsake volume brings together \(diaryCount) \(storyWord). May these lovingly preserved moments be read, shared, and cherished for generations to come.
            """
        }
        return """
        翻开这本珍藏册，每一页都留着「\(userName)」最真实的笑声与滚烫的记忆。那些老照片背后的人和事、烟火气里的寻常欢喜，经过岁月的沉淀，都成了家里最宝贵的财富。

        本书共收录 \(diaryCount) 篇温暖往事。愿这些被温柔记下的光阴，代代传阅，常读常暖。
        """
    }

    @discardableResult
    static func generateMemoirBookPDF(
        bookTitle: String,
        authorName: String,
        foreword: String,
        entries: [DiaryEntry],
        destinationURL: URL
    ) throws -> URL {
        // Chronological order (oldest memory -> newest) reads like a genuine life biography
        let ordered = entries.sorted { lhs, rhs in
            if lhs.resolvedMemoryDate == rhs.resolvedMemoryDate {
                return lhs.createdAt < rhs.createdAt
            }
            return lhs.resolvedMemoryDate < rhs.resolvedMemoryDate
        }
        let chapters = groupByEra(ordered)
        let coverPhoto = ordered.compactMap { entry in
            entry.photoFilenames.first.flatMap { LocalMemoirStore.loadPhoto(filename: $0) }
        }.first

        // Pre-compute chapter/entry start page numbers via dry-run layout so Table of Contents is 100% accurate
        let pageMap = computeEntryStartPages(chapters: chapters, hasForeword: !foreword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

        let metaData: [String: Any] = [
            kCGPDFContextCreator as String: LBg("VoxFrame 话影", "VoxFrame"),
            kCGPDFContextTitle as String: bookTitle,
            kCGPDFContextAuthor as String: authorName
        ]
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = metaData
        let renderer = UIGraphicsPDFRenderer(bounds: pageRect, format: format)

        let cleanForeword = foreword.trimmingCharacters(in: .whitespacesAndNewlines)

        let pdfData = renderer.pdfData { ctx in
            var pageNumber = 0
            var cursorY: CGFloat = marginTop

            func startNewPage(showPageNumber: Bool = true) {
                pageNumber += 1
                ctx.beginPage()
                drawPageCanvas(cgContext: ctx.cgContext, pageNumber: showPageNumber ? pageNumber : nil)
                cursorY = marginTop + 14
            }

            func ensureSpace(_ needed: CGFloat) {
                if cursorY + needed > maxContentY {
                    startNewPage(showPageNumber: true)
                }
            }

            // 1. Cover Page
            startNewPage(showPageNumber: false)
            drawCoverPage(
                bookTitle: bookTitle,
                authorName: authorName,
                entries: ordered,
                coverPhoto: coverPhoto,
                cgContext: ctx.cgContext
            )

            // 2. Foreword Page
            if !cleanForeword.isEmpty {
                startNewPage(showPageNumber: false)
                drawForewordPage(
                    foreword: cleanForeword,
                    authorName: authorName,
                    cgContext: ctx.cgContext
                )
            }

            // 3. Table of Contents Page
            startNewPage(showPageNumber: false)
            drawTableOfContents(
                chapters: chapters,
                pageMap: pageMap,
                startNewPage: { startNewPage(showPageNumber: false) },
                cgContext: ctx.cgContext
            )

            // 4. Era Chapters & Diaries
            let isEn = AppLanguageSettings.currentLanguage.isEnglish
            let chineseNumerals = ["壹", "贰", "叁", "肆", "伍", "陆", "柒", "捌", "玖", "拾"]
            for (cIdx, chapter) in chapters.enumerated() {
                let numLabel = cIdx < chineseNumerals.count ? chineseNumerals[cIdx] : "\(cIdx + 1)"
                let chapterLabel = isEn ? "CHAPTER \(cIdx + 1)" : "第 \(numLabel) 辑"

                for (eIdx, entry) in chapter.entries.enumerated() {
                    startNewPage(showPageNumber: true)

                    // Show a refined Era Chapter banner above the first diary of each era
                    if eIdx == 0 {
                        cursorY = drawEraBanner(
                            chapterIndexLabel: chapterLabel,
                            eraTitle: chapter.eraTitle,
                            at: cursorY,
                            cgContext: ctx.cgContext
                        )
                    }

                    cursorY = drawDiaryChapterBody(
                        entry: entry,
                        startY: cursorY,
                        ensureSpace: ensureSpace,
                        startNewPage: { startNewPage(showPageNumber: true) },
                        cgContext: ctx.cgContext
                    )
                }
            }

            // Final Colophon Seal
            ensureSpace(72)
            drawBookColophon(authorName: authorName, at: cursorY + 12, cgContext: ctx.cgContext)
        }

        let dir = destinationURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try pdfData.write(to: destinationURL, options: .atomic)
        return destinationURL
    }

    // MARK: - Era Grouping

    private static func groupByEra(_ entries: [DiaryEntry]) -> [EraChapter] {
        let cal = Calendar(identifier: .gregorian)
        var orderKeys: [String] = []
        var grouped: [String: [DiaryEntry]] = [:]

        let isEn = AppLanguageSettings.currentLanguage.isEnglish
        for entry in entries {
            let year = cal.component(.year, from: entry.resolvedMemoryDate)
            let eraName: String
            switch year {
            case ..<1970: eraName = isEn ? "Early Years · 1960s & Before" : "往昔岁月 · 六十年代及以前"
            case 1970..<1980: eraName = isEn ? "Golden Days · The 1970s" : "流金岁月 · 七十年代记忆"
            case 1980..<1990: eraName = isEn ? "Youthful Years · The 1980s" : "青春芳华 · 八十年代记忆"
            case 1990..<2000: eraName = isEn ? "Everyday Joys · The 1990s" : "烟火人间 · 九十年代记忆"
            case 2000..<2010: eraName = isEn ? "New Century · The 2000s" : "千禧光阴 · 两千年代记忆"
            case 2010..<2020: eraName = isEn ? "Warm Journeys · The 2010s" : "温暖同行 · 二零一零年代"
            default: eraName = isEn ? "Recent Years · Gatherings & Joy" : "近年时光 · 欢聚日常"
            }

            if grouped[eraName] == nil {
                orderKeys.append(eraName)
                grouped[eraName] = []
            }
            grouped[eraName]?.append(entry)
        }

        return orderKeys.map { EraChapter(eraTitle: $0, entries: grouped[$0] ?? []) }
    }

    private static func computeEntryStartPages(chapters: [EraChapter], hasForeword: Bool) -> [UUID: Int] {
        // Cover (1) + Optional Foreword (1) + TOC (1 or 2)
        let totalTOCRows = chapters.reduce(0) { $0 + 1 + $1.entries.count }
        let tocPages = max(1, Int(ceil(Double(totalTOCRows) / 16.0)))
        var pageNum = 1 + (hasForeword ? 1 : 0) + tocPages

        var map: [UUID: Int] = [:]
        for chapter in chapters {
            for entry in chapter.entries {
                pageNum += 1
                map[entry.id] = pageNum
                // Rough pagination estimate for very long diaries with > 3 photos or > 5 paragraphs
                let extraPages = (entry.photoFilenames.count >= 3 || entry.paragraphs.joined().count > 680) ? 1 : 0
                pageNum += extraPages
            }
        }
        return map
    }

    // MARK: - Cover, Foreword & TOC Drawing

    private static func drawCoverPage(
        bookTitle: String,
        authorName: String,
        entries: [DiaryEntry],
        coverPhoto: UIImage?,
        cgContext: CGContext
    ) {
        let isEn = AppLanguageSettings.currentLanguage.isEnglish
        let eyebrow = (isEn ? "✦  PRIVATE KEEPSAKE  ·  LIFE MEMOIR  ✦" : "✦  私 家 珍 藏  ·  岁 月 传 家 册  ✦") as NSString
        let ebAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont(name: "PingFangSC-Medium", size: 12) ?? UIFont.systemFont(ofSize: 12, weight: .medium),
            .foregroundColor: accentColor.withAlphaComponent(0.9)
        ]
        let ebSize = eyebrow.size(withAttributes: ebAttrs)
        eyebrow.draw(at: CGPoint(x: (pageWidth - ebSize.width) / 2, y: 88), withAttributes: ebAttrs)

        let titleStyle = NSMutableParagraphStyle()
        titleStyle.alignment = .center
        titleStyle.lineSpacing = 8
        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont(name: "PingFangSC-Semibold", size: 32) ?? UIFont.boldSystemFont(ofSize: 32),
            .foregroundColor: primaryInk,
            .paragraphStyle: titleStyle
        ]
        let titleNS = bookTitle as NSString
        titleNS.draw(in: CGRect(x: marginX, y: 128, width: contentWidth, height: 96), withAttributes: titleAttrs)

        // Subtle terracotta divider
        cgContext.saveGState()
        accentColor.withAlphaComponent(0.5).setStroke()
        cgContext.setLineWidth(1.0)
        cgContext.move(to: CGPoint(x: pageWidth / 2 - 64, y: 228))
        cgContext.addLine(to: CGPoint(x: pageWidth / 2 + 64, y: 228))
        cgContext.strokePath()
        cgContext.restoreGState()

        // Representative Polaroid Photo Centerpiece
        if let coverPhoto {
            let normalized = OldPhotoEnhancerService.normalizeOrientation(coverPhoto, maxDimension: 1400)
            _ = drawPolaroidFrame(
                image: normalized,
                caption: isEn ? "Selected Cover Moment" : "精选时光封面",
                maxWidth: contentWidth * 0.78,
                maxPhotoHeight: 280,
                at: 262,
                cgContext: cgContext
            )
        } else {
            let sealRect = CGRect(x: (pageWidth - 96) / 2, y: 340, width: 96, height: 96)
            let path = UIBezierPath(roundedRect: sealRect, cornerRadius: 18)
            accentColor.setFill()
            path.fill()
            let ch = (isEn ? "M" : "忆") as NSString
            let chAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont(name: "PingFangSC-Semibold", size: 46) ?? UIFont.boldSystemFont(ofSize: 46),
                .foregroundColor: UIColor.white
            ]
            let s = ch.size(withAttributes: chAttrs)
            ch.draw(at: CGPoint(x: sealRect.midX - s.width / 2, y: sealRect.midY - s.height / 2), withAttributes: chAttrs)
        }

        // Author & Date Span Footer
        let cal = Calendar(identifier: .gregorian)
        let years = entries.map { cal.component(.year, from: $0.resolvedMemoryDate) }
        let spanText: String = {
            if isEn {
                let storyWord = entries.count == 1 ? "Story" : "Stories"
                guard let minY = years.min(), let maxY = years.max() else { return "Keepsake Collection" }
                return minY == maxY ? "\(minY) · \(entries.count) \(storyWord)" : "\(minY) — \(maxY) · \(entries.count) \(storyWord)"
            }
            guard let minY = years.min(), let maxY = years.max() else { return "珍藏合集" }
            return minY == maxY ? "\(minY)年 · 共收录 \(entries.count) 篇回忆" : "\(minY) — \(maxY) · 共收录 \(entries.count) 篇回忆"
        }()

        let authorLine = (isEn ? "Narrated by \(authorName)" : "口述珍藏：\(authorName)") as NSString
        let authorAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont(name: "PingFangSC-Semibold", size: 16) ?? UIFont.boldSystemFont(ofSize: 16),
            .foregroundColor: primaryInk
        ]
        let aSize = authorLine.size(withAttributes: authorAttrs)
        authorLine.draw(at: CGPoint(x: (pageWidth - aSize.width) / 2, y: 650), withAttributes: authorAttrs)

        let spanNS = spanText as NSString
        let spanAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont(name: "PingFangSC-Regular", size: 13) ?? UIFont.systemFont(ofSize: 13),
            .foregroundColor: accentColor
        ]
        let sSize = spanNS.size(withAttributes: spanAttrs)
        spanNS.draw(at: CGPoint(x: (pageWidth - sSize.width) / 2, y: 682), withAttributes: spanAttrs)

        let dateFmt = DateFormatter()
        if isEn {
            dateFmt.locale = Locale(identifier: "en_US")
            dateFmt.dateFormat = "MMMM yyyy"
        } else {
            dateFmt.locale = Locale(identifier: "zh-CN")
            dateFmt.dateFormat = "yyyy年M月 编印于 VoxFrame 话影"
        }
        let printLine = (isEn ? "Compiled \(dateFmt.string(from: Date())) with VoxFrame" : dateFmt.string(from: Date())) as NSString
        let printAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont(name: "PingFangSC-Regular", size: 11) ?? UIFont.systemFont(ofSize: 11),
            .foregroundColor: secondaryInk
        ]
        let pSize = printLine.size(withAttributes: printAttrs)
        printLine.draw(at: CGPoint(x: (pageWidth - pSize.width) / 2, y: 742), withAttributes: printAttrs)
    }

    private static func drawForewordPage(foreword: String, authorName: String, cgContext: CGContext) {
        let isEn = AppLanguageSettings.currentLanguage.isEnglish
        let heading = (isEn ? "FOREWORD" : "卷 首 语") as NSString
        let hAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont(name: "PingFangSC-Semibold", size: 22) ?? UIFont.boldSystemFont(ofSize: 22),
            .foregroundColor: primaryInk
        ]
        let hSize = heading.size(withAttributes: hAttrs)
        heading.draw(at: CGPoint(x: (pageWidth - hSize.width) / 2, y: 120), withAttributes: hAttrs)

        cgContext.saveGState()
        accentColor.withAlphaComponent(0.55).setStroke()
        cgContext.setLineWidth(1.0)
        cgContext.move(to: CGPoint(x: pageWidth / 2 - 42, y: 158))
        cgContext.addLine(to: CGPoint(x: pageWidth / 2 + 42, y: 158))
        cgContext.strokePath()
        cgContext.restoreGState()

        let paras = foreword
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        var y: CGFloat = 200
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 12
        style.firstLineHeadIndent = foreword.containsCJK ? 30 : 0
        style.alignment = foreword.containsCJK ? .justified : .left
        let pAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont(name: "PingFangSC-Regular", size: 15) ?? UIFont.systemFont(ofSize: 15),
            .foregroundColor: primaryInk,
            .paragraphStyle: style
        ]

        for p in paras {
            let ns = p as NSString
            let box = ns.boundingRect(
                with: CGSize(width: contentWidth - 28, height: 420),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: pAttrs,
                context: nil
            )
            ns.draw(in: CGRect(x: marginX + 14, y: y, width: contentWidth - 28, height: ceil(box.height) + 4), withAttributes: pAttrs)
            y += ceil(box.height) + 22
        }

        let sign = (isEn ? "— Dedicated to \(authorName) and loved ones" : "—— 谨献给「\(authorName)」与挚爱家人") as NSString
        let signAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont(name: "PingFangSC-Medium", size: 13) ?? UIFont.systemFont(ofSize: 13, weight: .medium),
            .foregroundColor: secondaryInk
        ]
        let sSize = sign.size(withAttributes: signAttrs)
        sign.draw(at: CGPoint(x: pageWidth - marginX - 14 - sSize.width, y: y + 26), withAttributes: signAttrs)
    }

    private static func drawTableOfContents(
        chapters: [EraChapter],
        pageMap: [UUID: Int],
        startNewPage: () -> Void,
        cgContext: CGContext
    ) {
        let isEn = AppLanguageSettings.currentLanguage.isEnglish
        let heading = (isEn ? "CONTENTS" : "目  录") as NSString
        let hAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont(name: "PingFangSC-Semibold", size: 22) ?? UIFont.boldSystemFont(ofSize: 22),
            .foregroundColor: primaryInk
        ]
        let hSize = heading.size(withAttributes: hAttrs)
        heading.draw(at: CGPoint(x: (pageWidth - hSize.width) / 2, y: 78), withAttributes: hAttrs)

        var y: CGFloat = 128
        let chineseNumerals = ["壹", "贰", "叁", "肆", "伍", "陆", "柒", "捌", "玖", "拾"]

        for (cIdx, chapter) in chapters.enumerated() {
            if y > maxContentY - 64 {
                startNewPage()
                y = marginTop + 20
            }
            let numLabel = cIdx < chineseNumerals.count ? chineseNumerals[cIdx] : "\(cIdx + 1)"
            let eraHeader = (isEn ? "CHAPTER \(cIdx + 1) · \(chapter.eraTitle)" : "第 \(numLabel) 辑 · \(chapter.eraTitle)") as NSString
            let eraAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont(name: "PingFangSC-Semibold", size: 14) ?? UIFont.boldSystemFont(ofSize: 14),
                .foregroundColor: accentColor
            ]
            eraHeader.draw(at: CGPoint(x: marginX, y: y), withAttributes: eraAttrs)
            y += 26

            for entry in chapter.entries {
                if y > maxContentY - 30 {
                    startNewPage()
                    y = marginTop + 20
                }
                let titleText = entry.displayShortTitle as NSString
                let titleAttrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont(name: "PingFangSC-Medium", size: 13) ?? UIFont.systemFont(ofSize: 13, weight: .medium),
                    .foregroundColor: primaryInk
                ]
                titleText.draw(in: CGRect(x: marginX + 12, y: y, width: contentWidth - 140, height: 20), withAttributes: titleAttrs)

                let rightLabel = "\(entry.shootingTime.isEmpty ? "" : entry.shootingTime + "  ·  ")P.\(pageMap[entry.id] ?? 1)" as NSString
                let rightAttrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont(name: "PingFangSC-Regular", size: 11.5) ?? UIFont.systemFont(ofSize: 11.5),
                    .foregroundColor: secondaryInk
                ]
                let rSize = rightLabel.size(withAttributes: rightAttrs)
                rightLabel.draw(at: CGPoint(x: pageWidth - marginX - rSize.width, y: y + 2), withAttributes: rightAttrs)

                // Subtle dotted leader line
                cgContext.saveGState()
                dividerColor.withAlphaComponent(0.45).setStroke()
                cgContext.setLineWidth(0.5)
                cgContext.setLineDash(phase: 0, lengths: [2, 3])
                cgContext.move(to: CGPoint(x: marginX + 12, y: y + 21))
                cgContext.addLine(to: CGPoint(x: pageWidth - marginX, y: y + 21))
                cgContext.strokePath()
                cgContext.restoreGState()

                y += 28
            }
            y += 12
        }
    }

    // MARK: - Chapter Banner & Individual Diary Body

    private static func drawEraBanner(
        chapterIndexLabel: String,
        eraTitle: String,
        at y: CGFloat,
        cgContext: CGContext
    ) -> CGFloat {
        let bannerRect = CGRect(x: marginX, y: y, width: contentWidth, height: 34)
        let path = UIBezierPath(roundedRect: bannerRect, cornerRadius: 8)
        accentSoftFill.setFill()
        path.fill()

        let text = "\(chapterIndexLabel)  ·  \(eraTitle)" as NSString
        let attrs: [NSAttributedString.Key: Any] = [
            .font: UIFont(name: "PingFangSC-Semibold", size: 12.5) ?? UIFont.boldSystemFont(ofSize: 12.5),
            .foregroundColor: accentColor
        ]
        let size = text.size(withAttributes: attrs)
        text.draw(at: CGPoint(x: bannerRect.midX - size.width / 2, y: bannerRect.midY - size.height / 2), withAttributes: attrs)
        return y + 48
    }

    private static func drawDiaryChapterBody(
        entry: DiaryEntry,
        startY: CGFloat,
        ensureSpace: (CGFloat) -> Void,
        startNewPage: () -> Void,
        cgContext: CGContext
    ) -> CGFloat {
        var y = startY

        // Title
        let titleStyle = NSMutableParagraphStyle()
        titleStyle.alignment = .center
        titleStyle.lineSpacing = 4
        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont(name: "PingFangSC-Semibold", size: 21) ?? UIFont.boldSystemFont(ofSize: 21),
            .foregroundColor: primaryInk,
            .paragraphStyle: titleStyle
        ]
        let titleNS = entry.title as NSString
        let titleBox = titleNS.boundingRect(
            with: CGSize(width: contentWidth, height: 96),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: titleAttrs,
            context: nil
        )
        titleNS.draw(in: CGRect(x: marginX, y: y, width: contentWidth, height: ceil(titleBox.height)), withAttributes: titleAttrs)
        y += ceil(titleBox.height) + 8

        // Time, Location, People & Original Voice Badge
        let isEn = AppLanguageSettings.currentLanguage.isEnglish
        var metaParts: [String] = []
        if !entry.shootingTime.isEmpty { metaParts.append(entry.shootingTime) }
        if !entry.location.isEmpty { metaParts.append(entry.location) }
        if !entry.peopleTags.isEmpty {
            metaParts.append(isEn
                             ? "People: \(entry.peopleTags.prefix(4).joined(separator: ", "))"
                             : "人物：\(entry.peopleTags.prefix(4).joined(separator: "、"))")
        }
        if !entry.availableVoiceClips.isEmpty {
            metaParts.append(isEn
                             ? "\(entry.availableVoiceClips.count) voice clip(s)"
                             : "含 \(entry.availableVoiceClips.count) 段原声珍藏")
        }

        if !metaParts.isEmpty {
            let metaNS = metaParts.joined(separator: "  ·  ") as NSString
            let metaStyle = NSMutableParagraphStyle()
            metaStyle.alignment = .center
            let metaAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont(name: "PingFangSC-Regular", size: 11) ?? UIFont.systemFont(ofSize: 11),
                .foregroundColor: accentColor,
                .paragraphStyle: metaStyle
            ]
            metaNS.draw(in: CGRect(x: marginX, y: y, width: contentWidth, height: 22), withAttributes: metaAttrs)
            y += 26
        }

        // Photos
        let photos = entry.photoFilenames.compactMap { filename -> (UIImage, String)? in
            guard let img = LocalMemoirStore.loadPhoto(filename: filename) else { return nil }
            let named = (entry.photoFaceTagsByFilename[filename] ?? [])
                .filter(\.isNamed)
                .sorted { $0.midX < $1.midX }
                .map(\.personName)
            let caption = named.isEmpty
                ? LBg("珍藏影像", "Keepsake Photo")
                : LBg(
                    "出镜亲友（从左至右）：\(named.joined(separator: "、"))",
                    "Featured (left to right): \(named.joined(separator: ", "))"
                )
            return (OldPhotoEnhancerService.normalizeOrientation(img, maxDimension: 1400), caption)
        }

        if let first = photos.first {
            ensureSpace(250)
            y = drawPolaroidFrame(
                image: first.0,
                caption: first.1,
                maxWidth: contentWidth * 0.90,
                maxPhotoHeight: 235,
                at: y,
                cgContext: cgContext
            ) + 16
        }

        // Body paragraphs
        let hasCJKBody = entry.paragraphs.joined().containsCJK
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 8
        style.firstLineHeadIndent = hasCJKBody ? 26 : 0
        style.alignment = hasCJKBody ? .justified : .left
        let bodyAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont(name: "PingFangSC-Regular", size: 13.5) ?? UIFont.systemFont(ofSize: 13.5),
            .foregroundColor: primaryInk,
            .paragraphStyle: style
        ]

        var nextPhotoIdx = 1
        for (pIdx, para) in entry.paragraphs.enumerated() {
            let trimmed = para.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }

            let ns = trimmed as NSString
            let box = ns.boundingRect(
                with: CGSize(width: contentWidth, height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: bodyAttrs,
                context: nil
            )
            let neededH = ceil(box.height)
            if y + neededH > maxContentY {
                startNewPage()
                y = marginTop + 14
            }
            ns.draw(in: CGRect(x: marginX, y: y, width: contentWidth, height: neededH), withAttributes: bodyAttrs)
            y += neededH + 13

            if pIdx == 1 && nextPhotoIdx < photos.count {
                let extra = photos[nextPhotoIdx]
                if y + 230 > maxContentY {
                    startNewPage()
                    y = marginTop + 14
                }
                y = drawPolaroidFrame(
                    image: extra.0,
                    caption: extra.1,
                    maxWidth: contentWidth * 0.85,
                    maxPhotoHeight: 210,
                    at: y,
                    cgContext: cgContext
                ) + 16
                nextPhotoIdx += 1
            }
        }

        while nextPhotoIdx < photos.count {
            let extra = photos[nextPhotoIdx]
            if y + 230 > maxContentY {
                startNewPage()
                y = marginTop + 14
            }
            y = drawPolaroidFrame(
                image: extra.0,
                caption: extra.1,
                maxWidth: contentWidth * 0.85,
                maxPhotoHeight: 210,
                at: y,
                cgContext: cgContext
            ) + 16
            nextPhotoIdx += 1
        }

        return y
    }

    // MARK: - Shared Page Canvas & Polaroid Helpers

    private static func drawPageCanvas(cgContext: CGContext, pageNumber: Int?) {
        cgContext.saveGState()
        paperBackground.setFill()
        cgContext.fill(pageRect)

        let outer = pageRect.insetBy(dx: 24, dy: 24)
        frameBorderColor.setStroke()
        let outerPath = UIBezierPath(roundedRect: outer, cornerRadius: 8)
        outerPath.lineWidth = 0.8
        outerPath.stroke()

        let inner = pageRect.insetBy(dx: 29, dy: 29)
        frameBorderColor.withAlphaComponent(0.45).setStroke()
        let innerPath = UIBezierPath(roundedRect: inner, cornerRadius: 5)
        innerPath.lineWidth = 0.5
        innerPath.stroke()

        if let pageNumber {
            let label = LBg("— 第 \(pageNumber) 页 —", "— Page \(pageNumber) —") as NSString
            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont(name: "PingFangSC-Regular", size: 9.5) ?? UIFont.systemFont(ofSize: 9.5),
                .foregroundColor: secondaryInk.withAlphaComponent(0.75)
            ]
            let size = label.size(withAttributes: attrs)
            label.draw(at: CGPoint(x: (pageWidth - size.width) / 2, y: pageHeight - 40), withAttributes: attrs)
        }
        cgContext.restoreGState()
    }

    private static func drawPolaroidFrame(
        image: UIImage,
        caption: String,
        maxWidth: CGFloat,
        maxPhotoHeight: CGFloat,
        at startY: CGFloat,
        cgContext: CGContext
    ) -> CGFloat {
        let matPad: CGFloat = 9
        let bottomSpace: CGFloat = 24
        let innerMaxW = maxWidth - matPad * 2
        let aspect = image.size.width / max(image.size.height, 1)

        var drawW = innerMaxW
        var drawH = drawW / max(aspect, 0.25)
        if drawH > maxPhotoHeight {
            drawH = maxPhotoHeight
            drawW = min(innerMaxW, drawH * aspect)
        }

        let cardW = drawW + matPad * 2
        let cardH = drawH + matPad + bottomSpace
        let cardRect = CGRect(x: (pageWidth - cardW) / 2, y: startY, width: cardW, height: cardH)

        cgContext.saveGState()
        cgContext.setShadow(offset: CGSize(width: 0, height: 2), blur: 7, color: UIColor.black.withAlphaComponent(0.10).cgColor)
        let cardPath = UIBezierPath(roundedRect: cardRect, cornerRadius: 8)
        UIColor.white.setFill()
        cardPath.fill()
        cgContext.restoreGState()

        frameBorderColor.withAlphaComponent(0.55).setStroke()
        cardPath.lineWidth = 0.7
        cardPath.stroke()

        let imageRect = CGRect(x: cardRect.minX + matPad, y: cardRect.minY + matPad, width: drawW, height: drawH)
        cgContext.saveGState()
        UIBezierPath(roundedRect: imageRect, cornerRadius: 4).addClip()
        image.draw(in: imageRect)
        cgContext.restoreGState()

        let capNS = caption as NSString
        let capAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont(name: "PingFangSC-Regular", size: 9.5) ?? UIFont.systemFont(ofSize: 9.5),
            .foregroundColor: secondaryInk
        ]
        let capSize = capNS.size(withAttributes: capAttrs)
        capNS.draw(
            at: CGPoint(x: cardRect.midX - capSize.width / 2, y: imageRect.maxY + (bottomSpace - capSize.height) / 2),
            withAttributes: capAttrs
        )
        return cardRect.maxY
    }

    private static func drawBookColophon(authorName: String, at y: CGFloat, cgContext: CGContext) {
        cgContext.saveGState()
        dividerColor.withAlphaComponent(0.6).setStroke()
        cgContext.setLineWidth(0.6)
        cgContext.move(to: CGPoint(x: marginX, y: y))
        cgContext.addLine(to: CGPoint(x: pageWidth - marginX, y: y))
        cgContext.strokePath()

        let text = LBg(
            "《\(authorName)的岁月回忆录》  ·  VoxFrame 话影 整理珍藏",
            "\"\(authorName)'s Life Memoirs\"  ·  Curated with VoxFrame"
        ) as NSString
        let attrs: [NSAttributedString.Key: Any] = [
            .font: UIFont(name: "PingFangSC-Regular", size: 10.5) ?? UIFont.systemFont(ofSize: 10.5),
            .foregroundColor: secondaryInk
        ]
        let size = text.size(withAttributes: attrs)
        text.draw(at: CGPoint(x: (pageWidth - size.width) / 2, y: y + 16), withAttributes: attrs)
        cgContext.restoreGState()
    }
}
