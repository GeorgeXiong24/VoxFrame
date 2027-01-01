import SwiftUI
import Observation

// MARK: - Design Tokens

enum AppTheme {
    /// Warm paper alabaster canvas, calm and restful on elderly eyes
    static let background = Color(red: 0.976, green: 0.968, blue: 0.952)
    /// Slightly deeper warm stone for sidebar & secondary surfaces
    static let sidebarBackground = Color(red: 0.958, green: 0.946, blue: 0.924)
    /// Subtle warm muted pill/chip fill
    static let surfaceMuted = Color(red: 0.945, green: 0.932, blue: 0.910)
    /// Clean elevated paper card surface
    static let cardSurface = Color(red: 1.0, green: 0.998, blue: 0.992)
    /// Refined warm persimmon/terracotta accent (restrained, less neon)
    static let accent = Color(red: 0.84, green: 0.40, blue: 0.17)
    static let accentLight = Color(red: 0.91, green: 0.50, blue: 0.25)
    static let accentSoftFill = Color(red: 0.85, green: 0.42, blue: 0.18).opacity(0.11)
    /// Deep warm charcoal ink for crisp high contrast
    static let primaryText = Color(red: 0.13, green: 0.15, blue: 0.20)
    static let secondaryText = Color(red: 0.45, green: 0.45, blue: 0.48)
    static let subtleBorder = Color(red: 0.16, green: 0.14, blue: 0.12).opacity(0.09)
    static let cardBorder = Color(red: 0.16, green: 0.14, blue: 0.12).opacity(0.11)

    static let accentGradient = LinearGradient(
        colors: [accentLight, accent],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
}

// MARK: - Global Font Size Settings

@Observable
@MainActor
final class AppFontSettings {
    static let shared = AppFontSettings()

    static let minScale: Double = 0.85
    static let maxScale: Double = 1.60
    static let defaultScale: Double = 1.00

    private static let defaultsKey = "pcm_app_font_scale_v1"

    /// Multiplier applied to readable text across the app (default 1.0).
    var scale: Double {
        didSet {
            let clamped = min(Self.maxScale, max(Self.minScale, scale))
            if clamped != scale {
                scale = clamped
                return
            }
            UserDefaults.standard.set(scale, forKey: Self.defaultsKey)
        }
    }

    var isDefault: Bool {
        abs(scale - Self.defaultScale) < 0.015
    }

    var sizeLabel: String {
        switch scale {
        case ..<0.92: return L("偏小", "Small")
        case 0.92..<0.98: return L("较小", "Compact")
        case 0.98..<1.03: return L("默认", "Default")
        case 1.03..<1.20: return L("较大", "Medium-Large")
        case 1.20..<1.40: return L("大号", "Large")
        default: return L("特大", "Extra Large")
        }
    }

    private init() {
        let saved = UserDefaults.standard.double(forKey: Self.defaultsKey)
        if saved >= Self.minScale && saved <= Self.maxScale {
            self.scale = saved
        } else {
            self.scale = Self.defaultScale
        }
    }

    func scaled(_ base: CGFloat, maxScale: Double? = nil) -> CGFloat {
        let effectiveScale = maxScale.map { min(scale, $0) } ?? scale
        return (base * CGFloat(effectiveScale)).rounded(.toNearestOrAwayFromZero)
    }

    func resetToDefault() {
        scale = Self.defaultScale
    }
}

// MARK: - User Profile Models

enum UserGender: String, CaseIterable, Identifiable {
    case male = "男"
    case female = "女"
    case unspecified = "保密"

    var id: String { rawValue }

    @MainActor
    var displayName: String {
        switch self {
        case .male: return L("男", "Male")
        case .female: return L("女", "Female")
        case .unspecified: return L("保密", "Private")
        }
    }

    var symbolName: String {
        switch self {
        case .male: return "figure.stand"
        case .female: return "figure.stand.dress"
        case .unspecified: return "sparkles"
        }
    }
}

struct UserProfile {
    var nickname: String = ""
    var gender: UserGender = .unspecified
    var avatarImage: UIImage? = nil

    @MainActor
    var displayName: String {
        let trimmed = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? L("朋友", "Friend") : trimmed
    }
}

// MARK: - Chat History & Message Models

struct ChatHistoryItem: Identifiable, Equatable {
    let id: UUID
    let title: String
    let dateText: String // 月/日 e.g. "12/14"

    init(id: UUID = UUID(), title: String, dateText: String) {
        self.id = id
        self.title = title
        self.dateText = dateText
    }
}

enum ChatRole: String, Codable {
    case user
    case assistant
}

struct ChatMessage: Identifiable, Codable, Equatable {
    let id: UUID
    let role: ChatRole
    var text: String
    let timestamp: Date
    /// If non-nil, renders a direct button beneath this AI message to jump straight into that Diary page.
    var linkedDiaryID: UUID?
    var isError: Bool
    /// Optional real recorded elder voice clip preserved when this message was spoken.
    var voiceClip: ElderVoiceClip?

    init(
        id: UUID = UUID(),
        role: ChatRole,
        text: String,
        timestamp: Date = Date(),
        linkedDiaryID: UUID? = nil,
        isError: Bool = false,
        voiceClip: ElderVoiceClip? = nil
    ) {
        self.id = id
        self.role = role
        self.text = text
        self.timestamp = timestamp
        self.linkedDiaryID = linkedDiaryID
        self.isError = isError
        self.voiceClip = voiceClip
    }
}

// MARK: - Session Memory Notes (Key Facts Recorded by AI)

struct SessionMemoryNotes: Codable, Equatable {
    var confirmedTime: String = ""
    var confirmedLocation: String = ""
    var people: [String] = []
    var keyFacts: [String] = []

    var isEmpty: Bool {
        confirmedTime.isEmpty && confirmedLocation.isEmpty && people.isEmpty && keyFacts.isEmpty
    }

    var compactPromptSummary: String {
        let isEn = AppLanguageSettings.currentLanguage.isEnglish
        if isEmpty {
            return isEn ? "No confirmed key facts yet." : "暂无已确认的重点信息。"
        }
        var lines: [String] = []
        if !confirmedTime.isEmpty {
            lines.append(isEn ? "Time: \(confirmedTime)" : "拍摄时间：\(confirmedTime)")
        }
        if !confirmedLocation.isEmpty {
            lines.append(isEn ? "Location: \(confirmedLocation)" : "拍摄地点：\(confirmedLocation)")
        }
        if !people.isEmpty {
            lines.append(isEn ? "People: \(people.joined(separator: ", "))" : "相关人物：\(people.joined(separator: "、"))")
        }
        if !keyFacts.isEmpty {
            lines.append(isEn ? "Key memories: \(keyFacts.joined(separator: "; "))" : "关键记忆点：\(keyFacts.joined(separator: "；"))")
        }
        return lines.joined(separator: "\n")
    }

    mutating func seedFromEXIFIfEmpty(_ metadataList: [PhotoMetadata]) {
        if confirmedTime.isEmpty,
           let firstDate = metadataList.compactMap({ $0.captureDateText }).first(where: { !$0.isEmpty }) {
            confirmedTime = firstDate
        }
        if confirmedLocation.isEmpty,
           let firstLoc = metadataList.compactMap({ $0.locationText }).first(where: { !$0.isEmpty }) {
            confirmedLocation = firstLoc
        }
    }

    mutating func merge(patch: ExtractedMemoryPatch) {
        if let time = patch.time?.trimmingCharacters(in: .whitespacesAndNewlines), !time.isEmpty {
            confirmedTime = time
        }
        if let loc = patch.location?.trimmingCharacters(in: .whitespacesAndNewlines), !loc.isEmpty {
            confirmedLocation = loc
        }
        if let newPeople = patch.people {
            for person in newPeople {
                let trimmed = person.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty && !people.contains(trimmed) {
                    people.append(trimmed)
                }
            }
        }
        if let newFacts = patch.facts {
            for fact in newFacts {
                let trimmed = fact.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty && !keyFacts.contains(trimmed) {
                    keyFacts.append(trimmed)
                }
            }
            if keyFacts.count > 18 {
                keyFacts = Array(keyFacts.suffix(18))
            }
        }
    }
}

// MARK: - Confirmed Photo Item

struct PendingPhotoItem: Identifiable {
    let id: UUID
    let image: UIImage
    let metadata: PhotoMetadata
    var faceTags: [PhotoFaceTag]

    init(
        id: UUID = UUID(),
        image: UIImage,
        metadata: PhotoMetadata = PhotoMetadata(),
        faceTags: [PhotoFaceTag] = []
    ) {
        self.id = id
        self.image = image
        self.metadata = metadata
        self.faceTags = faceTags
    }
}

struct PhotoCardItem: Identifiable {
    let id: UUID
    let image: UIImage
    let filename: String
    let metadata: PhotoMetadata
    var faceTags: [PhotoFaceTag]

    init(
        id: UUID = UUID(),
        image: UIImage,
        filename: String = "",
        metadata: PhotoMetadata = PhotoMetadata(),
        faceTags: [PhotoFaceTag] = []
    ) {
        self.id = id
        self.image = image
        self.filename = filename
        self.metadata = metadata
        self.faceTags = faceTags
    }
}

// MARK: - Persisted Session Record

struct ChatSessionRecord: Identifiable, Codable {
    let id: UUID
    var title: String
    var dateText: String
    var updatedAt: Date
    var photoFilenames: [String]
    var photoMetadataList: [PhotoMetadata]
    var photoFaceTagsByFilename: [String: [PhotoFaceTag]]
    var messages: [ChatMessage]
    var memoryNotes: SessionMemoryNotes
    var aiQuestionCount: Int
    var generatedDiaryID: UUID?

    enum CodingKeys: String, CodingKey {
        case id, title, dateText, updatedAt, photoFilenames, photoMetadataList
        case photoFaceTagsByFilename, messages, memoryNotes, aiQuestionCount, generatedDiaryID
    }

    init(
        id: UUID,
        title: String,
        dateText: String,
        updatedAt: Date,
        photoFilenames: [String],
        photoMetadataList: [PhotoMetadata],
        photoFaceTagsByFilename: [String: [PhotoFaceTag]] = [:],
        messages: [ChatMessage],
        memoryNotes: SessionMemoryNotes,
        aiQuestionCount: Int,
        generatedDiaryID: UUID?
    ) {
        self.id = id
        self.title = title
        self.dateText = dateText
        self.updatedAt = updatedAt
        self.photoFilenames = photoFilenames
        self.photoMetadataList = photoMetadataList
        self.photoFaceTagsByFilename = photoFaceTagsByFilename
        self.messages = messages
        self.memoryNotes = memoryNotes
        self.aiQuestionCount = aiQuestionCount
        self.generatedDiaryID = generatedDiaryID
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        dateText = try c.decode(String.self, forKey: .dateText)
        updatedAt = try c.decode(Date.self, forKey: .updatedAt)
        photoFilenames = try c.decode([String].self, forKey: .photoFilenames)
        photoMetadataList = try c.decode([PhotoMetadata].self, forKey: .photoMetadataList)
        photoFaceTagsByFilename = try c.decodeIfPresent([String: [PhotoFaceTag]].self, forKey: .photoFaceTagsByFilename) ?? [:]
        messages = try c.decode([ChatMessage].self, forKey: .messages)
        memoryNotes = try c.decode(SessionMemoryNotes.self, forKey: .memoryNotes)
        aiQuestionCount = try c.decode(Int.self, forKey: .aiQuestionCount)
        generatedDiaryID = try c.decodeIfPresent(UUID.self, forKey: .generatedDiaryID)
    }
}

// MARK: - Diary Models

struct DiaryRevisionMessage: Identifiable, Codable, Equatable {
    let id: UUID
    let role: ChatRole
    let text: String
    let timestamp: Date

    init(id: UUID = UUID(), role: ChatRole, text: String, timestamp: Date = Date()) {
        self.id = id
        self.role = role
        self.text = text
        self.timestamp = timestamp
    }
}

enum DiarySortOption: String, CaseIterable, Identifiable {
    case createdNewest = "记录时间（最新）"
    case createdOldest = "记录时间（最早）"
    case memoryNewest = "回忆时间（由近到远）"
    case memoryOldest = "回忆时间（由远到近）"

    var id: String { rawValue }

    @MainActor
    var displayTitle: String {
        switch self {
        case .createdNewest: return L("记录时间（最新）", "Date Saved (Newest)")
        case .createdOldest: return L("记录时间（最早）", "Date Saved (Oldest)")
        case .memoryNewest: return L("回忆时间（由近到远）", "Memory Date (Newest)")
        case .memoryOldest: return L("回忆时间（由远到近）", "Memory Date (Oldest)")
        }
    }

    @MainActor
    var shortLabel: String {
        switch self {
        case .createdNewest, .createdOldest: return L("记录时间", "Saved")
        case .memoryNewest, .memoryOldest: return L("回忆时间", "Memory")
        }
    }
}

struct DiaryEntry: Identifiable, Codable, Equatable {
    let id: UUID
    var sourceSessionID: UUID?
    var title: String
    var shootingTime: String
    var location: String
    var paragraphs: [String]
    var photoFilenames: [String]
    var pdfFilename: String
    let createdAt: Date
    var updatedAt: Date
    var revisionHistory: [DiaryRevisionMessage]
    /// Preserved original voice storytelling clips recorded during the conversation.
    var voiceClips: [ElderVoiceClip]
    /// People mentioned in this diary or tagged on its photos (for person filtering & keepsake captions).
    var peopleTags: [String]
    /// Per-photo face tags keyed by photo filename.
    var photoFaceTagsByFilename: [String: [PhotoFaceTag]]

    var pdfURL: URL {
        LocalMemoirStore.pdfURL(for: pdfFilename)
    }

    var availableVoiceClips: [ElderVoiceClip] {
        voiceClips.filter(\.fileExists)
    }

    enum CodingKeys: String, CodingKey {
        case id, sourceSessionID, title, shootingTime, location, paragraphs, photoFilenames
        case pdfFilename, docxFilename
        case createdAt, updatedAt, revisionHistory
        case voiceClips, peopleTags, photoFaceTagsByFilename
    }

    init(
        id: UUID,
        sourceSessionID: UUID?,
        title: String,
        shootingTime: String,
        location: String,
        paragraphs: [String],
        photoFilenames: [String],
        pdfFilename: String,
        createdAt: Date,
        updatedAt: Date,
        revisionHistory: [DiaryRevisionMessage],
        voiceClips: [ElderVoiceClip] = [],
        peopleTags: [String] = [],
        photoFaceTagsByFilename: [String: [PhotoFaceTag]] = [:]
    ) {
        self.id = id
        self.sourceSessionID = sourceSessionID
        self.title = title
        self.shootingTime = shootingTime
        self.location = location
        self.paragraphs = paragraphs
        self.photoFilenames = photoFilenames
        self.pdfFilename = pdfFilename
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.revisionHistory = revisionHistory
        self.voiceClips = voiceClips
        self.peopleTags = peopleTags
        self.photoFaceTagsByFilename = photoFaceTagsByFilename
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        sourceSessionID = try c.decodeIfPresent(UUID.self, forKey: .sourceSessionID)
        title = try c.decode(String.self, forKey: .title)
        shootingTime = try c.decode(String.self, forKey: .shootingTime)
        location = try c.decode(String.self, forKey: .location)
        paragraphs = try c.decode([String].self, forKey: .paragraphs)
        photoFilenames = try c.decode([String].self, forKey: .photoFilenames)
        if let pdf = try c.decodeIfPresent(String.self, forKey: .pdfFilename), !pdf.isEmpty {
            pdfFilename = pdf
        } else if let legacyDocx = try c.decodeIfPresent(String.self, forKey: .docxFilename), !legacyDocx.isEmpty {
            pdfFilename = legacyDocx.replacingOccurrences(of: ".docx", with: ".pdf")
        } else {
            pdfFilename = LocalMemoirStore.makeUniquePDFFilename(for: title, diaryID: id)
        }
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        updatedAt = try c.decode(Date.self, forKey: .updatedAt)
        revisionHistory = try c.decodeIfPresent([DiaryRevisionMessage].self, forKey: .revisionHistory) ?? []
        voiceClips = try c.decodeIfPresent([ElderVoiceClip].self, forKey: .voiceClips) ?? []
        peopleTags = try c.decodeIfPresent([String].self, forKey: .peopleTags) ?? []
        photoFaceTagsByFilename = try c.decodeIfPresent([String: [PhotoFaceTag]].self, forKey: .photoFaceTagsByFilename) ?? [:]
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encodeIfPresent(sourceSessionID, forKey: .sourceSessionID)
        try c.encode(title, forKey: .title)
        try c.encode(shootingTime, forKey: .shootingTime)
        try c.encode(location, forKey: .location)
        try c.encode(paragraphs, forKey: .paragraphs)
        try c.encode(photoFilenames, forKey: .photoFilenames)
        try c.encode(pdfFilename, forKey: .pdfFilename)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encode(updatedAt, forKey: .updatedAt)
        try c.encode(revisionHistory, forKey: .revisionHistory)
        try c.encode(voiceClips, forKey: .voiceClips)
        try c.encode(peopleTags, forKey: .peopleTags)
        try c.encode(photoFaceTagsByFilename, forKey: .photoFaceTagsByFilename)
    }

    /// Clean overview title with redundant leading date/time stripped (since time is shown below).
    var displayShortTitle: String {
        Self.stripLeadingTimePrefix(from: title, shootingTime: shootingTime)
    }

    /// Reusable helper that strips leading date/time/season prefixes so history & diary titles lead with the story summary.
    static func stripLeadingTimePrefix(from rawTitle: String, shootingTime: String = "") -> String {
        let trimmedTitle = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedTime = shootingTime.trimmingCharacters(in: .whitespacesAndNewlines)
        let separators = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "·-—–:：,，、"))

        var candidate = trimmedTitle

        // 1. Exact prefix match with shootingTime
        if !trimmedTime.isEmpty, candidate.hasPrefix(trimmedTime) {
            let rest = String(candidate.dropFirst(trimmedTime.count))
                .trimmingCharacters(in: separators)
            if !rest.isEmpty {
                return rest
            }
        }

        // 2. Common leading Chinese date/season/relative time prefix separated by whitespace (e.g. "2019年秋 西湖漫步")
        let patterns = [
            #"^\d{2,4}年(?:\d{1,2}月(?:\d{1,2}[日号]?)?|[春夏秋冬]天?|[春夏秋冬]|初|末|底|春节|国庆|端午|中秋|重阳)?[\s·\-—–:：]+"#,
            #"^\d{4}[-/.]\d{1,2}(?:[-/.]\d{1,2})?[\s·\-—–:：]+"#,
            #"^(?:大前年|前年|去年|今年|那年|某个|大概|约)[^\s·\-—–:：]{0,8}[\s·\-—–:：]+"#
        ]
        for pattern in patterns {
            if let range = candidate.range(of: pattern, options: .regularExpression) {
                let rest = String(candidate[range.upperBound...]).trimmingCharacters(in: separators)
                if !rest.isEmpty {
                    candidate = rest
                    break
                }
            }
        }

        return candidate.isEmpty ? trimmedTitle : candidate
    }

    /// Concise location label (e.g. "西班牙马德里伯纳乌球场" -> "西班牙伯纳乌") so both time & location fit cleanly in Diary overview cards.
    var displayCompactLocation: String {
        let raw = location.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return raw }

        // For English / non-CJK locations, preserve readable words instead of slicing CJK character counts
        if !raw.containsCJK {
            let parts = raw.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            if parts.count >= 2 {
                return parts.prefix(2).joined(separator: ", ")
            }
            return raw
        }

        guard raw.count > 6 else { return raw }

        // Remove common verbose administrative/venue suffixes
        var compact = raw
            .replacingOccurrences(of: "中华人民共和国", with: "")
            .replacingOccurrences(of: "自治区", with: "")
            .replacingOccurrences(of: "特别行政区", with: "")
            .replacingOccurrences(of: "风景区", with: "")
            .replacingOccurrences(of: "旅游区", with: "")
            .replacingOccurrences(of: "体育场", with: "")
            .replacingOccurrences(of: "足球场", with: "")
            .replacingOccurrences(of: "球场", with: "")
            .replacingOccurrences(of: "公园", with: "")
            .replacingOccurrences(of: " ", with: "")

        // If separated by punctuation (e.g. "西班牙·马德里·伯纳乌" or "浙江/杭州/西湖"), keep first + last meaningful parts
        let delimiters = CharacterSet(charactersIn: "·,，、/|-— ")
        let parts = compact.components(separatedBy: delimiters).filter { !$0.isEmpty }
        if parts.count >= 3 {
            let joined = parts.first! + parts.last!
            if joined.count <= 8 {
                return joined
            }
        }

        // Condense Chinese "XX省YY市ZZ..." -> keep city + landmark or country + landmark
        if let cityRange = compact.range(of: #"^.+?省(.+?市)"#, options: .regularExpression) {
            let withoutProv = compact.replacingOccurrences(of: #"^.+?省"#, with: "", options: .regularExpression)
            if withoutProv.count >= 2 && cityRange.lowerBound == compact.startIndex {
                compact = withoutProv
            }
        }
        compact = compact
            .replacingOccurrences(of: "市", with: "")
            .replacingOccurrences(of: "省", with: "")

        // For long compound names like "西班牙马德里伯纳乌" (> 7 chars), keep leading 3 chars + trailing 3 chars
        if compact.count > 7 {
            let prefix3 = String(compact.prefix(3))
            let suffix3 = String(compact.suffix(3))
            return prefix3 + suffix3
        }
        return compact
    }

    /// Best-effort chronological date parsed from `shootingTime` (supports exact dates, seasons, festivals, and relative years).
    var resolvedMemoryDate: Date {
        let text = shootingTime.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return createdAt }

        let cal = Calendar(identifier: .gregorian)
        let baseComps = cal.dateComponents([.year, .month, .day], from: createdAt)
        var year: Int? = nil
        var month: Int? = nil
        var day: Int? = nil

        let lowerText = text.lowercased()

        // Match 4-digit year (e.g. 2019年 / 2019-10-03 / Autumn 2019)
        if let yRange = text.range(of: #"(19|20)\d{2}"#, options: .regularExpression),
           let parsedYear = Int(text[yRange]) {
            year = parsedYear
        } else if text.contains("大前年") {
            year = (baseComps.year ?? 2026) - 3
        } else if text.contains("前年") {
            year = (baseComps.year ?? 2026) - 2
        } else if text.contains("去年") || lowerText.contains("last year") {
            year = (baseComps.year ?? 2026) - 1
        } else if text.contains("今年") || lowerText.contains("this year") {
            year = baseComps.year ?? 2026
        }

        // Match numeric month (e.g. 10月 or -10- or /10/)
        if let mRange = text.range(of: #"(?:(?<=年)|(?<=[-/.]))\d{1,2}(?=月|[-/.])"#, options: .regularExpression),
           let m = Int(text[mRange]), (1...12).contains(m) {
            month = m
        } else if let mRange = text.range(of: #"\d{1,2}(?=月)"#, options: .regularExpression),
                  let m = Int(text[mRange]), (1...12).contains(m) {
            month = m
        } else {
            // Season, English month & festival heuristics
            if text.contains("春节") || text.contains("过年") || text.contains("元旦") || lowerText.contains("jan") { month = 1 }
            else if text.contains("元宵") || lowerText.contains("feb") { month = 2 }
            else if lowerText.contains("mar") { month = 3 }
            else if text.contains("春") || text.contains("清明") || lowerText.contains("apr") || lowerText.contains("spring") { month = 4 }
            else if text.contains("五一") || text.contains("劳动节") || lowerText.contains("may") { month = 5 }
            else if text.contains("端午") || lowerText.contains("jun") { month = 6 }
            else if text.contains("夏") || lowerText.contains("jul") || lowerText.contains("summer") { month = 7 }
            else if lowerText.contains("aug") { month = 8 }
            else if text.contains("中秋") || lowerText.contains("sep") { month = 9 }
            else if text.contains("国庆") || text.contains("秋") || text.contains("重阳") || lowerText.contains("oct") || lowerText.contains("autumn") || lowerText.contains("fall") { month = 10 }
            else if lowerText.contains("nov") || lowerText.contains("thanksgiving") { month = 11 }
            else if text.contains("冬") || text.contains("年底") || lowerText.contains("dec") || lowerText.contains("winter") || lowerText.contains("christmas") { month = 12 }
        }

        // Match numeric day (e.g. 15日 / 15号)
        if let dRange = text.range(of: #"\d{1,2}(?=[日号])"#, options: .regularExpression),
           let d = Int(text[dRange]), (1...31).contains(d) {
            day = d
        } else if let dRange = text.range(of: #"(?<=[-/.])\d{1,2}$"#, options: .regularExpression),
                  let d = Int(text[dRange]), (1...31).contains(d) {
            day = d
        }

        guard let finalYear = year else { return createdAt }
        var comps = DateComponents()
        comps.year = finalYear
        comps.month = month ?? 6
        comps.day = day ?? 15
        return cal.date(from: comps) ?? createdAt
    }

    var fullReadableText: String {
        let isEn = AppLanguageSettings.currentLanguage.isEnglish || !title.containsCJK
        var chunks: [String] = [title]
        if !shootingTime.isEmpty {
            chunks.append(isEn ? "Time: \(shootingTime)." : "拍摄时间：\(shootingTime)。")
        }
        if !location.isEmpty {
            chunks.append(isEn ? "Location: \(location)." : "地点：\(location)。")
        }
        chunks.append(contentsOf: paragraphs)
        return chunks.joined(separator: "\n")
    }
}

// MARK: - Local Profile Persistence

private enum ProfileStorage {
    private static let hasLoggedInKey = "pcm_has_logged_in_v1"
    private static let nicknameKey = "pcm_user_nickname_v1"
    private static let genderKey = "pcm_user_gender_v1"
    private static let avatarFilename = "pcm_user_avatar.jpg"

    private static var avatarURL: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        return docs.appendingPathComponent(avatarFilename)
    }

    static func load() -> (isLoggedIn: Bool, profile: UserProfile) {
        let defaults = UserDefaults.standard
        let isLoggedIn = defaults.bool(forKey: hasLoggedInKey)
        let nickname = defaults.string(forKey: nicknameKey) ?? ""
        let genderRaw = defaults.string(forKey: genderKey) ?? UserGender.unspecified.rawValue
        let gender = UserGender(rawValue: genderRaw) ?? .unspecified

        var avatar: UIImage? = nil
        if let data = try? Data(contentsOf: avatarURL) {
            avatar = UIImage(data: data)
        }

        return (isLoggedIn, UserProfile(nickname: nickname, gender: gender, avatarImage: avatar))
    }

    static func save(isLoggedIn: Bool, profile: UserProfile) {
        let defaults = UserDefaults.standard
        defaults.set(isLoggedIn, forKey: hasLoggedInKey)
        defaults.set(profile.nickname, forKey: nicknameKey)
        defaults.set(profile.gender.rawValue, forKey: genderKey)

        if let avatar = profile.avatarImage,
           let jpegData = avatar.jpegData(compressionQuality: 0.85) {
            try? jpegData.write(to: avatarURL, options: .atomic)
        } else {
            try? FileManager.default.removeItem(at: avatarURL)
        }
    }

    static func clear() {
        let defaults = UserDefaults.standard
        defaults.set(false, forKey: hasLoggedInKey)
        defaults.removeObject(forKey: nicknameKey)
        defaults.removeObject(forKey: genderKey)
        try? FileManager.default.removeItem(at: avatarURL)
    }
}

// MARK: - Global Keyboard Helper & Voice Review Session

extension UIApplication {
    static func dismissKeyboard() {
        shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}

struct VoiceReviewSession: Identifiable {
    let id: UUID = UUID()
    let initialText: String
    let recentContext: String
    let knownMemory: SessionMemoryNotes
    let globalFamilySummary: String
    let confirmButtonTitle: String
    /// Temporary `.m4a` voice clip recorded during the main storytelling turn (moved to permanent storage on confirm).
    let capturedAudioURL: URL?
    let capturedDuration: Double
    let onConfirm: (_ confirmedText: String, _ voiceClip: ElderVoiceClip?) -> Void
}

// MARK: - App State

@Observable
@MainActor
final class AppState {
    // Auth & Onboarding
    var isLoggedIn: Bool = false
    var showProfileSetup: Bool = false
    var showProfileEditor: Bool = false
    var showVoiceSettings: Bool = false
    var activeVoiceReview: VoiceReviewSession? = nil
    var isVoiceRecordingActive: Bool = false
    var userProfile: UserProfile = UserProfile()

    // Navigation & Sidebar
    var isSidebarOpen: Bool = false
    /// Tracks active horizontal sidebar drag + brief cooldown so swiping right over chat cards (like "查看这篇日记")
    /// NEVER accidentally triggers a button tap underneath!
    var isSidebarSwipeInProgress: Bool = false
    var lastSidebarSwipeEndTime: Date = .distantPast
    var showDiaryView: Bool = false

    var shouldSuppressMainChatTap: Bool {
        isSidebarOpen || isSidebarSwipeInProgress || Date().timeIntervalSince(lastSidebarSwipeEndTime) < 0.28
    }
    /// When set while `showDiaryView` is true, DiaryView jumps directly into that specific diary.
    var activeDiaryID: UUID? = nil
    var historyItems: [ChatHistoryItem] = []
    var selectedHistoryID: UUID? = nil

    // Photo Selection & Confirmation Flow
    var isLoadingPhoto: Bool = false
    var pendingPhotoItems: [PendingPhotoItem] = []
    var confirmedPhotos: [PhotoCardItem] = []
    /// Tracks whether a full-screen photo preview or gallery overlay is open in MainChatView,
    /// so ContentView's sidebar edge-swipe does not compete with swiping between photos.
    var isPhotoOverlayPresented: Bool = false

    var pendingPhotos: [UIImage] {
        pendingPhotoItems.map { $0.image }
    }

    var hasConfirmedPhoto: Bool {
        !confirmedPhotos.isEmpty
    }

    // Active Conversation & AI State
    var currentSessionID: UUID = UUID()
    var messages: [ChatMessage] = []
    var sessionMemory: SessionMemoryNotes = SessionMemoryNotes()
    /// Counts how many times AI has asked/inquired in this conversation.
    /// Requirement 4e: once > 5 (i.e. >= 6), show "差不多就这么多信息了" button above the input box.
    var aiQuestionCount: Int = 0
    var isAIThinking: Bool = false
    var aiThinkingStatusText: String = L("正在认真思考...", "Thinking carefully...")
    var isGeneratingDiary: Bool = false
    var currentSessionDiaryID: UUID? = nil
    /// When user taps "补充更多信息", temporarily hides the 50/50 bar so they can freely add more details.
    var isAddingMoreDetails: Bool = false

    // Sidebar History Export State
    var isExportingSessionPDF: Bool = false
    var exportStatusText: String = L("正在总结聊天记录并生成精美 PDF...", "Summarizing chat and generating PDF...")

    // Diary Revisions State
    var isRevisingDiary: Bool = false

    // Persisted Stores
    var sessions: [ChatSessionRecord] = []
    var diaries: [DiaryEntry] = []
    var globalMemory: GlobalMemoryBook = GlobalMemoryBook()

    // Retry callback for transient network failures
    var lastFailedAction: (() -> Void)? = nil

    var hasActiveConversation: Bool {
        hasConfirmedPhoto || !messages.isEmpty
    }

    /// All distinct people names appearing across saved diaries (sorted by frequency) for DiaryView filtering.
    var allDiaryPeopleTags: [String] {
        var counts: [String: Int] = [:]
        for diary in diaries {
            for person in diary.peopleTags {
                let cleaned = GlobalMemoryBook.normalizePersonName(person)
                guard !cleaned.isEmpty else { continue }
                counts[cleaned, default: 0] += 1
            }
        }
        return counts.sorted { lhs, rhs in
            if lhs.value == rhs.value { return lhs.key < rhs.key }
            return lhs.value > rhs.value
        }.map(\.key)
    }

    var currentFaceTagsSummary: String {
        GlobalMemoryBook.formatFaceTagsSummary(photoTagsList: confirmedPhotos.map(\.faceTags))
    }

    /// Requirement 4e + Update 2: Show 50/50 bar ("差不多就这么多信息" | "补充更多信息") when AI inquiry count > 5.
    var shouldShowFinishChatButton: Bool {
        aiQuestionCount > 5 && !isGeneratingDiary && !isAIThinking && !isAddingMoreDetails
    }

    private static let shortMonthDayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "M/d"
        return f
    }()

    init() {
        let saved = ProfileStorage.load()
        self.isLoggedIn = saved.isLoggedIn
        self.userProfile = saved.profile
        self.sessions = LocalMemoirStore.loadSessions()
        self.diaries = LocalMemoirStore.loadDiaries()
        self.globalMemory = LocalMemoirStore.loadGlobalMemory()
        self.syncHistoryItems()
    }

    // MARK: - Profile Actions

    func completeProfileSetup(nickname: String, gender: UserGender, avatar: UIImage?) {
        userProfile.nickname = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        userProfile.gender = gender
        userProfile.avatarImage = avatar
        ProfileStorage.save(isLoggedIn: true, profile: userProfile)
        withAnimation(.spring(response: 0.52, dampingFraction: 0.86)) {
            showProfileSetup = false
            isLoggedIn = true
        }
    }

    func updateUserProfile(nickname: String, gender: UserGender, avatar: UIImage?) {
        userProfile.nickname = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        userProfile.gender = gender
        userProfile.avatarImage = avatar
        ProfileStorage.save(isLoggedIn: true, profile: userProfile)
        withAnimation(.spring(response: 0.40, dampingFraction: 0.86)) {
            showProfileEditor = false
        }
    }

    func logout() {
        UIApplication.dismissKeyboard()
        TextToSpeechService.shared.stop()

        if hasActiveConversation {
            persistCurrentSession()
        }

        ProfileStorage.clear()

        withAnimation(.spring(response: 0.45, dampingFraction: 0.86)) {
            isLoggedIn = false
            showProfileSetup = false
            showProfileEditor = false
            showVoiceSettings = false
            activeVoiceReview = nil
            isVoiceRecordingActive = false
            isSidebarOpen = false
            isSidebarSwipeInProgress = false
            showDiaryView = false
            activeDiaryID = nil
            isPhotoOverlayPresented = false
            userProfile = UserProfile()

            currentSessionID = UUID()
            selectedHistoryID = nil
            confirmedPhotos = []
            pendingPhotoItems = []
            isLoadingPhoto = false
            messages = []
            sessionMemory = SessionMemoryNotes()
            aiQuestionCount = 0
            currentSessionDiaryID = nil
            isAddingMoreDetails = false
            isAIThinking = false
            isGeneratingDiary = false
            isRevisingDiary = false
            isExportingSessionPDF = false
            lastFailedAction = nil
        }
    }

    // MARK: - Conversation Lifecycle

    func confirmPendingPhotosAndAnalyze() {
        guard !pendingPhotoItems.isEmpty else { return }
        let incoming = pendingPhotoItems
        let savedItems: [PhotoCardItem] = incoming.map { pending in
            let filename = LocalMemoirStore.savePhoto(pending.image, id: pending.id)
            return PhotoCardItem(
                id: pending.id,
                image: pending.image,
                filename: filename,
                metadata: pending.metadata,
                faceTags: pending.faceTags
            )
        }

        withAnimation(.spring(response: 0.60, dampingFraction: 0.84)) {
            confirmedPhotos.append(contentsOf: savedItems)
            pendingPhotoItems = []
        }

        let newMetadata = savedItems.map { $0.metadata }
        sessionMemory.seedFromEXIFIfEmpty(newMetadata)
        // Seed OCR date clue if EXIF date is absent (e.g. scanned physical vintage photo)
        if sessionMemory.confirmedTime.isEmpty,
           let ocrClue = newMetadata.compactMap(\.ocrDateClue).first(where: { !$0.isEmpty }) {
            sessionMemory.confirmedTime = ocrClue
        }

        // Sync tagged people and chatted PHAsset IDs into GlobalMemoryBook
        let taggedPeople = savedItems.flatMap { $0.faceTags.filter(\.isNamed).map(\.personName) }
        for person in taggedPeople where !sessionMemory.people.contains(person) {
            sessionMemory.people.append(person)
        }
        globalMemory.recordPeople(taggedPeople)
        globalMemory.markAssetIDsAsChatted(newMetadata.compactMap(\.assetIdentifier))
        LocalMemoirStore.saveGlobalMemory(globalMemory)

        persistCurrentSession()

        let imagesToInspect = savedItems.map { $0.image }
        let targetSessionID = currentSessionID
        requestInitialPhotoAnalysis(images: imagesToInspect, metadata: newMetadata, sessionID: targetSessionID)
    }

    func updatePendingPhotoFaceTags(photoID: UUID, tags: [PhotoFaceTag]) {
        guard let idx = pendingPhotoItems.firstIndex(where: { $0.id == photoID }) else { return }
        pendingPhotoItems[idx].faceTags = tags
        let names = tags.filter(\.isNamed).map(\.personName)
        if !names.isEmpty {
            globalMemory.recordPeople(names)
            LocalMemoirStore.saveGlobalMemory(globalMemory)
        }
    }

    func updateConfirmedPhotoFaceTags(photoID: UUID, tags: [PhotoFaceTag]) {
        guard let idx = confirmedPhotos.firstIndex(where: { $0.id == photoID }) else { return }
        confirmedPhotos[idx].faceTags = tags
        let names = tags.filter(\.isNamed).map(\.personName)
        for name in names where !sessionMemory.people.contains(name) {
            sessionMemory.people.append(name)
        }
        if !names.isEmpty {
            globalMemory.recordPeople(names)
            LocalMemoirStore.saveGlobalMemory(globalMemory)
        }
        persistCurrentSession()
    }

    /// Starts a warm photo-free reminiscence chat directly from a Home "年代话匣子" prompt card.
    func startEraTopicConversation(topicTitle: String, openingQuestion: String) {
        UIApplication.dismissKeyboard()
        TextToSpeechService.shared.stop()
        withAnimation(.spring(response: 0.48, dampingFraction: 0.84)) {
            currentSessionID = UUID()
            selectedHistoryID = nil
            confirmedPhotos = []
            pendingPhotoItems = []
            isLoadingPhoto = false
            sessionMemory = SessionMemoryNotes(keyFacts: [L("话题：\(topicTitle)", "Topic: \(topicTitle)")])
            aiQuestionCount = 1
            currentSessionDiaryID = nil
            isAddingMoreDetails = false
            isAIThinking = false
            isGeneratingDiary = false
            lastFailedAction = nil
            let openingMsg = ChatMessage(role: .assistant, text: openingQuestion)
            messages = [openingMsg]
        }
        persistCurrentSession(preferredTitle: topicTitle)
        if let firstMsg = messages.first {
            TextToSpeechService.shared.autoSpeakIfEnabled(
                id: "msg_\(firstMsg.id.uuidString)",
                text: firstMsg.text
            )
        }
    }

    private func requestInitialPhotoAnalysis(
        images: [UIImage],
        metadata: [PhotoMetadata],
        sessionID: UUID
    ) {
        isAIThinking = true
        aiThinkingStatusText = L("正在仔细看您的照片...", "Looking closely at your photo...")
        lastFailedAction = nil

        let historySnapshot = messages
        let userName = userProfile.displayName
        let userGender = userProfile.gender
        let familySummary = globalMemory.compactFamilyPromptSummary
        let faceSummary = currentFaceTagsSummary

        Task { [weak self] in
            guard let self else { return }
            do {
                let reply = try await CommandCodeAIService.shared.analyzeUploadedPhotos(
                    images: images,
                    metadataList: metadata,
                    existingHistory: historySnapshot,
                    userName: userName,
                    userGender: userGender,
                    globalFamilySummary: familySummary,
                    faceTagsSummary: faceSummary
                )
                guard self.currentSessionID == sessionID else { return }
                if let patch = reply.extractedMemory {
                    self.sessionMemory.merge(patch: patch)
                    if let newPeople = patch.people, !newPeople.isEmpty {
                        self.globalMemory.recordPeople(newPeople)
                        LocalMemoirStore.saveGlobalMemory(self.globalMemory)
                    }
                }
                let aiMsg = ChatMessage(role: .assistant, text: reply.displayText)
                withAnimation(.spring(response: 0.42, dampingFraction: 0.84)) {
                    self.isAIThinking = false
                    self.isAddingMoreDetails = false
                    self.messages.append(aiMsg)
                    if !reply.shouldGenerateDiary {
                        self.aiQuestionCount += 1
                    }
                }
                self.persistCurrentSession()

                if reply.shouldGenerateDiary {
                    self.generateDiaryFromCurrentConversation()
                } else {
                    TextToSpeechService.shared.autoSpeakIfEnabled(
                        id: "msg_\(aiMsg.id.uuidString)",
                        text: aiMsg.text
                    )
                }
            } catch {
                guard self.currentSessionID == sessionID else { return }
                let friendly = (error as? LocalizedError)?.errorDescription ?? L("网络稍微有点慢，点一下按钮我再试一次哦。", "The network is a bit slow. Tap below and I'll try again.")
                withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) {
                    self.isAIThinking = false
                    self.messages.append(ChatMessage(role: .assistant, text: friendly, isError: true))
                }
                self.lastFailedAction = { [weak self] in
                    guard let self else { return }
                    self.removeTrailingErrorMessage()
                    self.requestInitialPhotoAnalysis(images: images, metadata: metadata, sessionID: sessionID)
                }
            }
        }
    }

    /// Appends user's message (plus optional preserved original voice clip) and triggers AI follow-up reply.
    func commitUserMessage(_ text: String, voiceClip: ElderVoiceClip? = nil) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        TextToSpeechService.shared.stop()
        removeTrailingErrorMessage()

        var resolvedClip = voiceClip
        if var clip = resolvedClip {
            clip.transcript = trimmed
            resolvedClip = clip
        }

        let userMsg = ChatMessage(role: .user, text: trimmed, voiceClip: resolvedClip)
        withAnimation(.spring(response: 0.38, dampingFraction: 0.82)) {
            messages.append(userMsg)
        }
        persistCurrentSession()

        // Directly trigger built-in diary generation if user clearly asks to wrap up & generate diary
        if shouldDirectlyTriggerDiaryGeneration(for: trimmed) {
            generateDiaryFromCurrentConversation()
            return
        }

        let targetSessionID = currentSessionID
        requestFollowUpReply(sessionID: targetSessionID)
    }

    private func shouldDirectlyTriggerDiaryGeneration(for text: String) -> Bool {
        guard !isGeneratingDiary else { return false }
        let hasSubstantiveContext = !confirmedPhotos.isEmpty || messages.filter({ $0.role == .user }).count >= 2
        guard hasSubstantiveContext else { return false }

        let normalized = text
            .lowercased()
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "，", with: "")
            .replacingOccurrences(of: "。", with: "")
        let lowerSpaced = text.lowercased()

        // Guard against negations like "先别生成日记" / "don't generate diary yet"
        let negations = ["先别", "不要", "别生成", "不生成", "别写", "不写", "还没说完", "等一下", "等等", "暂不", "先不"]
        let enNegations = ["don't", "do not", "not yet", "wait", "hold on", "don't generate", "not ready"]
        if negations.contains(where: { normalized.contains($0) })
            || enNegations.contains(where: { lowerSpaced.contains($0) }) {
            return false
        }

        let explicitPhrases = [
            "生成日记", "写日记吧", "写日记了", "写成日记", "整理成日记", "整理日记",
            "出日记", "做成日记", "开始生成", "帮我生成", "直接生成", "可以生成了"
        ]
        let enExplicitPhrases = [
            "generate diary", "create diary", "write the diary", "write my diary",
            "make the diary", "finish the diary", "turn this into a diary"
        ]
        if explicitPhrases.contains(where: { normalized.contains($0) })
            || enExplicitPhrases.contains(where: { lowerSpaced.contains($0) }) {
            return true
        }

        // e.g. "信息就这么多了" / "that's all" combined with wrap-up cue
        let wrapUpCues = ["就这么多", "就这些了", "差不多了", "说完了", "讲完了", "没别的事了", "没有别的了"]
        if wrapUpCues.contains(where: { normalized.contains($0) }) &&
            (normalized.contains("日记") || normalized.contains("生成") || normalized.contains("整理") || normalized.count <= 14) {
            return true
        }
        let enWrapUpCues = ["that's all", "that's enough", "i'm done", "all done", "nothing else"]
        if enWrapUpCues.contains(where: { lowerSpaced.contains($0) }) &&
            (lowerSpaced.contains("diary") || lowerSpaced.contains("story") || text.count <= 28) {
            return true
        }

        return false
    }

    private func requestFollowUpReply(sessionID: UUID) {
        isAIThinking = true
        aiThinkingStatusText = L("正在认真倾听思考...", "Listening & thinking...")
        lastFailedAction = nil

        let messagesSnapshot = messages
        let photosSnapshot = confirmedPhotos.map { $0.image }
        let memorySnapshot = sessionMemory
        let turnNum = aiQuestionCount
        let userName = userProfile.displayName
        let familySummary = globalMemory.compactFamilyPromptSummary
        let faceSummary = currentFaceTagsSummary

        Task { [weak self] in
            guard let self else { return }
            do {
                let reply = try await CommandCodeAIService.shared.sendConversationTurn(
                    messages: messagesSnapshot,
                    photos: photosSnapshot,
                    knownMemory: memorySnapshot,
                    aiTurnNumber: turnNum,
                    userName: userName,
                    globalFamilySummary: familySummary,
                    faceTagsSummary: faceSummary
                )
                guard self.currentSessionID == sessionID else { return }
                if let patch = reply.extractedMemory {
                    self.sessionMemory.merge(patch: patch)
                    if let newPeople = patch.people, !newPeople.isEmpty {
                        self.globalMemory.recordPeople(newPeople)
                        LocalMemoirStore.saveGlobalMemory(self.globalMemory)
                    }
                }
                let aiMsg = ChatMessage(role: .assistant, text: reply.displayText)
                withAnimation(.spring(response: 0.42, dampingFraction: 0.84)) {
                    self.isAIThinking = false
                    self.isAddingMoreDetails = false
                    self.messages.append(aiMsg)
                    if !reply.shouldGenerateDiary {
                        self.aiQuestionCount += 1
                    }
                }
                self.persistCurrentSession()

                if reply.shouldGenerateDiary {
                    self.generateDiaryFromCurrentConversation()
                } else {
                    TextToSpeechService.shared.autoSpeakIfEnabled(
                        id: "msg_\(aiMsg.id.uuidString)",
                        text: aiMsg.text
                    )
                }
            } catch {
                guard self.currentSessionID == sessionID else { return }
                let friendly = (error as? LocalizedError)?.errorDescription ?? L("网络稍微有点慢，点一下按钮我再试一次哦。", "The network is a bit slow. Tap below and I'll try again.")
                withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) {
                    self.isAIThinking = false
                    self.messages.append(ChatMessage(role: .assistant, text: friendly, isError: true))
                }
                self.lastFailedAction = { [weak self] in
                    guard let self else { return }
                    self.removeTrailingErrorMessage()
                    self.requestFollowUpReply(sessionID: sessionID)
                }
            }
        }
    }

    // MARK: - Diary Generation (.docx + Entry + Direct Jump Link)

    func generateDiaryFromCurrentConversation() {
        guard !isGeneratingDiary else { return }
        TextToSpeechService.shared.stop()
        removeTrailingErrorMessage()

        withAnimation(.spring(response: 0.36, dampingFraction: 0.84)) {
            isGeneratingDiary = true
        }
        lastFailedAction = nil

        let sessionID = currentSessionID
        let messagesSnapshot = messages
        let memorySnapshot = sessionMemory
        let photosSnapshot = confirmedPhotos
        let userName = userProfile.displayName
        let faceSummary = currentFaceTagsSummary

        // Collect all valid elder storytelling voice clips from this conversation (exclude tiny wrap-up commands)
        let preservedVoiceClips: [ElderVoiceClip] = messagesSnapshot.compactMap { msg in
            guard msg.role == .user, let clip = msg.voiceClip, clip.fileExists else { return nil }
            if shouldDirectlyTriggerDiaryGeneration(for: msg.text) && msg.text.count <= 14 {
                return nil
            }
            return clip
        }

        // Gather merged people tags from both photo face-tagging and AI memory extraction
        var mergedPeople: [String] = []
        let faceTaggedNames = photosSnapshot.flatMap { $0.faceTags.filter(\.isNamed).map(\.personName) }
        for raw in faceTaggedNames + memorySnapshot.people {
            let clean = GlobalMemoryBook.normalizePersonName(raw)
            if !clean.isEmpty && !mergedPeople.contains(clean) {
                mergedPeople.append(clean)
            }
        }
        var faceTagsMap: [String: [PhotoFaceTag]] = [:]
        for item in photosSnapshot where !item.filename.isEmpty && !item.faceTags.isEmpty {
            faceTagsMap[item.filename] = item.faceTags
        }

        Task { [weak self] in
            guard let self else { return }
            do {
                let generated = try await CommandCodeAIService.shared.generateDiary(
                    messages: messagesSnapshot,
                    knownMemory: memorySnapshot,
                    photoCount: photosSnapshot.count,
                    userName: userName,
                    faceTagsSummary: faceSummary
                )

                let diaryID = UUID()
                let finalTitle = generated.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? L("温暖回忆日记", "Warm Memory Diary")
                    : generated.title.trimmingCharacters(in: .whitespacesAndNewlines)
                let shootingTime = generated.shootingTime.trimmingCharacters(in: .whitespacesAndNewlines)
                let location = generated.location.trimmingCharacters(in: .whitespacesAndNewlines)
                let paragraphs = generated.paragraphs
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }

                let pdfFilename = LocalMemoirStore.makeUniquePDFFilename(for: finalTitle, diaryID: diaryID)
                let pdfURL = LocalMemoirStore.pdfURL(for: pdfFilename)

                try PDFDiaryGenerator.generatePDF(
                    title: finalTitle,
                    shootingTime: shootingTime,
                    location: location,
                    paragraphs: paragraphs,
                    images: photosSnapshot.map { $0.image },
                    destinationURL: pdfURL
                )

                let entry = DiaryEntry(
                    id: diaryID,
                    sourceSessionID: sessionID,
                    title: finalTitle,
                    shootingTime: shootingTime,
                    location: location,
                    paragraphs: paragraphs,
                    photoFilenames: photosSnapshot.map { $0.filename }.filter { !$0.isEmpty },
                    pdfFilename: pdfFilename,
                    createdAt: Date(),
                    updatedAt: Date(),
                    revisionHistory: [],
                    voiceClips: preservedVoiceClips,
                    peopleTags: mergedPeople,
                    photoFaceTagsByFilename: faceTagsMap
                )

                self.diaries.insert(entry, at: 0)
                LocalMemoirStore.saveDiaries(self.diaries)
                if !mergedPeople.isEmpty {
                    self.globalMemory.recordPeople(mergedPeople)
                    LocalMemoirStore.saveGlobalMemory(self.globalMemory)
                }

                guard self.currentSessionID == sessionID else {
                    self.isGeneratingDiary = false
                    return
                }

                self.currentSessionDiaryID = diaryID
                UINotificationFeedbackGenerator().notificationOccurred(.success)

                let doneMsg = ChatMessage(
                    role: .assistant,
                    text: L(
                        "日记已完成！我已经把您讲的这些珍贵回忆和照片都整理成了《\(finalTitle)》并保存好了。",
                        "Your diary is ready! I've gathered your cherished story and photos into \"\(finalTitle)\" and saved it for you."
                    ),
                    linkedDiaryID: diaryID
                )
                withAnimation(.spring(response: 0.44, dampingFraction: 0.84)) {
                    self.isGeneratingDiary = false
                    self.isAddingMoreDetails = false
                    self.messages.append(doneMsg)
                }
                TextToSpeechService.shared.autoSpeakIfEnabled(
                    id: "msg_\(doneMsg.id.uuidString)",
                    text: doneMsg.text
                )
                self.persistCurrentSession(preferredTitle: finalTitle)
            } catch {
                guard self.currentSessionID == sessionID else {
                    self.isGeneratingDiary = false
                    return
                }
                let friendly = (error as? LocalizedError)?.errorDescription ?? L("整理日记时网络稍微慢了一点，点一下我再帮您生成哦。", "The network was a bit slow while creating your diary. Tap below to try again.")
                withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) {
                    self.isGeneratingDiary = false
                    self.messages.append(ChatMessage(role: .assistant, text: friendly, isError: true))
                }
                self.lastFailedAction = { [weak self] in
                    guard let self else { return }
                    self.removeTrailingErrorMessage()
                    self.generateDiaryFromCurrentConversation()
                }
            }
        }
    }

    // MARK: - Diary Revision (Bottom AI Chat inside Diary Detail)

    func reviseDiary(diaryID: UUID, instruction: String) async {
        let trimmed = instruction.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let index = diaries.firstIndex(where: { $0.id == diaryID }) else { return }

        TextToSpeechService.shared.stop()
        withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
            diaries[index].revisionHistory.append(DiaryRevisionMessage(role: .user, text: trimmed))
            isRevisingDiary = true
        }
        LocalMemoirStore.saveDiaries(diaries)

        let currentSnapshot = diaries[index]
        let userName = userProfile.displayName

        do {
            let revised = try await CommandCodeAIService.shared.reviseDiary(
                currentDiary: currentSnapshot,
                instruction: trimmed,
                userName: userName
            )

            guard let latestIndex = diaries.firstIndex(where: { $0.id == diaryID }) else {
                isRevisingDiary = false
                return
            }

            let newTitle = revised.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? diaries[latestIndex].title
                : revised.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let newTime = revised.shootingTime.trimmingCharacters(in: .whitespacesAndNewlines)
            let newLoc = revised.location.trimmingCharacters(in: .whitespacesAndNewlines)
            let newParagraphs = revised.paragraphs
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }

            // Regenerate the .pdf file cleanly so exported PDF matches the revised diary
            let oldFilename = diaries[latestIndex].pdfFilename
            var targetFilename = oldFilename.hasSuffix(".pdf")
                ? oldFilename
                : LocalMemoirStore.makeUniquePDFFilename(for: newTitle, diaryID: diaryID)
            if newTitle != diaries[latestIndex].title {
                targetFilename = LocalMemoirStore.makeUniquePDFFilename(for: newTitle, diaryID: diaryID)
            }
            let photos = diaries[latestIndex].photoFilenames.compactMap { LocalMemoirStore.loadPhoto(filename: $0) }
            try PDFDiaryGenerator.generatePDF(
                title: newTitle,
                shootingTime: newTime,
                location: newLoc,
                paragraphs: newParagraphs.isEmpty ? diaries[latestIndex].paragraphs : newParagraphs,
                images: photos,
                destinationURL: LocalMemoirStore.pdfURL(for: targetFilename)
            )
            if targetFilename != oldFilename {
                LocalMemoirStore.removeDocument(filename: oldFilename)
            }

            UINotificationFeedbackGenerator().notificationOccurred(.success)
            let revMsg = DiaryRevisionMessage(role: .assistant, text: revised.reply)
            withAnimation(.spring(response: 0.42, dampingFraction: 0.84)) {
                diaries[latestIndex].title = newTitle
                diaries[latestIndex].shootingTime = newTime
                diaries[latestIndex].location = newLoc
                if !newParagraphs.isEmpty {
                    diaries[latestIndex].paragraphs = newParagraphs
                }
                diaries[latestIndex].pdfFilename = targetFilename
                diaries[latestIndex].updatedAt = Date()
                diaries[latestIndex].revisionHistory.append(revMsg)
                isRevisingDiary = false
            }
            TextToSpeechService.shared.autoSpeakIfEnabled(
                id: "rev_\(revMsg.id.uuidString)",
                text: revMsg.text
            )
            LocalMemoirStore.saveDiaries(diaries)
        } catch {
            let friendly = (error as? LocalizedError)?.errorDescription ?? L("刚才修改时网络有点慢，您可以再说一次让我试试哦。", "The network was a bit slow while editing. Please tell me your change again.")
            if let latestIndex = diaries.firstIndex(where: { $0.id == diaryID }) {
                withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) {
                    diaries[latestIndex].revisionHistory.append(
                        DiaryRevisionMessage(role: .assistant, text: friendly)
                    )
                    isRevisingDiary = false
                }
                LocalMemoirStore.saveDiaries(diaries)
            } else {
                isRevisingDiary = false
            }
        }
    }

    func beginAddingMoreDetails() {
        withAnimation(.spring(response: 0.36, dampingFraction: 0.84)) {
            isAddingMoreDetails = true
        }
    }

    func deleteSession(id: UUID) {
        if let idx = sessions.firstIndex(where: { $0.id == id }) {
            withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) {
                sessions.remove(at: idx)
                syncHistoryItems()
            }
            LocalMemoirStore.saveSessions(sessions)
        }
        if currentSessionID == id {
            startNewConversation()
        }
    }

    /// Summarizes a historical chat session directly into a refined `.pdf` file for forwarding/exporting.
    func exportSessionAsPDF(sessionID: UUID) async throws -> URL {
        guard let record = sessions.first(where: { $0.id == sessionID }) else {
            throw AIServiceError.invalidResponse
        }

        // If this session already generated a diary whose .pdf exists, ensure & return it,
        // OR summarize freshly if there are newer messages since then.
        if let existingDiaryID = record.generatedDiaryID,
           let existingDiary = diaries.first(where: { $0.id == existingDiaryID }),
           let existingURL = ensurePDFURL(for: existingDiary.id),
           existingDiary.updatedAt >= record.updatedAt {
            return existingURL
        }

        withAnimation(.easeInOut(duration: 0.2)) {
            isExportingSessionPDF = true
            exportStatusText = L("正在总结聊天记录并生成精美 PDF...", "Summarizing chat and generating PDF...")
        }
        defer {
            withAnimation(.easeInOut(duration: 0.2)) {
                isExportingSessionPDF = false
            }
        }

        let photos = record.photoFilenames.compactMap { LocalMemoirStore.loadPhoto(filename: $0) }
        let generated = try await CommandCodeAIService.shared.generateDiary(
            messages: record.messages,
            knownMemory: record.memoryNotes,
            photoCount: photos.count,
            userName: userProfile.displayName
        )

        let exportID = UUID()
        let finalTitle = generated.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? record.title
            : generated.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let shootingTime = generated.shootingTime.trimmingCharacters(in: .whitespacesAndNewlines)
        let location = generated.location.trimmingCharacters(in: .whitespacesAndNewlines)
        let paragraphs = generated.paragraphs
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        let filename = LocalMemoirStore.makeUniquePDFFilename(for: finalTitle, diaryID: exportID)
        let destinationURL = LocalMemoirStore.pdfURL(for: filename)

        try PDFDiaryGenerator.generatePDF(
            title: finalTitle,
            shootingTime: shootingTime,
            location: location,
            paragraphs: paragraphs.isEmpty ? [record.title] : paragraphs,
            images: photos,
            destinationURL: destinationURL
        )
        return destinationURL
    }

    /// Guarantees the `.pdf` file for a diary exists on disk before forwarding/sharing.
    func ensurePDFURL(for diaryID: UUID) -> URL? {
        guard let idx = diaries.firstIndex(where: { $0.id == diaryID }) else { return nil }
        if !diaries[idx].pdfFilename.hasSuffix(".pdf") {
            diaries[idx].pdfFilename = LocalMemoirStore.makeUniquePDFFilename(for: diaries[idx].title, diaryID: diaryID)
            LocalMemoirStore.saveDiaries(diaries)
        }
        let entry = diaries[idx]
        let url = entry.pdfURL
        if FileManager.default.fileExists(atPath: url.path) {
            return url
        }
        let photos = entry.photoFilenames.compactMap { LocalMemoirStore.loadPhoto(filename: $0) }
        do {
            return try PDFDiaryGenerator.generatePDF(
                title: entry.title,
                shootingTime: entry.shootingTime,
                location: entry.location,
                paragraphs: entry.paragraphs,
                images: photos,
                destinationURL: url
            )
        } catch {
            return nil
        }
    }

    func deleteDiary(id: UUID) {
        if let idx = diaries.firstIndex(where: { $0.id == id }) {
            LocalMemoirStore.removeDocument(filename: diaries[idx].pdfFilename)
            withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) {
                diaries.remove(at: idx)
                if activeDiaryID == id {
                    activeDiaryID = nil
                }
            }
            LocalMemoirStore.saveDiaries(diaries)
        }
    }

    // MARK: - Navigation & Voice Review Helpers

    func presentVoiceReview(
        transcript: String,
        confirmButtonTitle: String? = nil,
        customContext: String? = nil,
        capturedAudioURL: URL? = nil,
        capturedDuration: Double = 0,
        onConfirm: @escaping (_ confirmedText: String, _ voiceClip: ElderVoiceClip?) -> Void
    ) {
        let trimmed = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        UIApplication.dismissKeyboard()
        TextToSpeechService.shared.stop()

        let resolvedConfirmTitle = confirmButtonTitle ?? L("确认发送", "Send")

        let recentDialogue: String = {
            if let customContext, !customContext.isEmpty {
                return customContext
            }
            return messages
                .filter { !$0.isError }
                .suffix(4)
                .map { ($0.role == .user ? "\(userProfile.displayName): " : L("助手：", "Assistant: ")) + $0.text }
                .joined(separator: "\n")
        }()

        withAnimation(.spring(response: 0.36, dampingFraction: 0.84)) {
            activeVoiceReview = VoiceReviewSession(
                initialText: trimmed,
                recentContext: recentDialogue,
                knownMemory: sessionMemory,
                globalFamilySummary: globalMemory.compactFamilyPromptSummary,
                confirmButtonTitle: resolvedConfirmTitle,
                capturedAudioURL: capturedAudioURL,
                capturedDuration: capturedDuration,
                onConfirm: onConfirm
            )
        }
    }

    func dismissVoiceReview() {
        UIApplication.dismissKeyboard()
        withAnimation(.spring(response: 0.30, dampingFraction: 0.88)) {
            activeVoiceReview = nil
        }
    }

    func openDiaryDirectly(id: UUID) {
        guard !shouldSuppressMainChatTap else { return }
        UIApplication.dismissKeyboard()
        TextToSpeechService.shared.stop()
        withAnimation(.spring(response: 0.40, dampingFraction: 0.86)) {
            isSidebarOpen = false
            activeDiaryID = id
            showDiaryView = true
        }
    }

    func openDiaryList() {
        UIApplication.dismissKeyboard()
        TextToSpeechService.shared.stop()
        withAnimation(.spring(response: 0.40, dampingFraction: 0.86)) {
            activeDiaryID = nil
            showDiaryView = true
        }
    }

    func loadSession(id: UUID) {
        guard let record = sessions.first(where: { $0.id == id }) else { return }
        UIApplication.dismissKeyboard()
        TextToSpeechService.shared.stop()

        let restoredPhotos: [PhotoCardItem] = record.photoFilenames.enumerated().compactMap { idx, name in
            guard let img = LocalMemoirStore.loadPhoto(filename: name) else { return nil }
            let meta = idx < record.photoMetadataList.count ? record.photoMetadataList[idx] : PhotoMetadata()
            let tags = record.photoFaceTagsByFilename[name] ?? []
            return PhotoCardItem(image: img, filename: name, metadata: meta, faceTags: tags)
        }

        withAnimation(.spring(response: 0.46, dampingFraction: 0.86)) {
            currentSessionID = record.id
            selectedHistoryID = record.id
            confirmedPhotos = restoredPhotos
            pendingPhotoItems = []
            isLoadingPhoto = false
            messages = record.messages
            sessionMemory = record.memoryNotes
            aiQuestionCount = record.aiQuestionCount
            currentSessionDiaryID = record.generatedDiaryID
            isAddingMoreDetails = false
            isAIThinking = false
            isGeneratingDiary = false
            lastFailedAction = nil
            isSidebarOpen = false
        }
    }

    func startNewConversation() {
        UIApplication.dismissKeyboard()
        TextToSpeechService.shared.stop()
        withAnimation(.spring(response: 0.60, dampingFraction: 0.84)) {
            currentSessionID = UUID()
            selectedHistoryID = nil
            confirmedPhotos = []
            pendingPhotoItems = []
            isLoadingPhoto = false
            messages = []
            sessionMemory = SessionMemoryNotes()
            aiQuestionCount = 0
            currentSessionDiaryID = nil
            isAddingMoreDetails = false
            isAIThinking = false
            isGeneratingDiary = false
            lastFailedAction = nil
            isSidebarOpen = false
        }
    }

    // MARK: - Session Persistence Helpers

    private func removeTrailingErrorMessage() {
        if messages.last?.isError == true {
            messages.removeLast()
        }
    }

    private func persistCurrentSession(preferredTitle: String? = nil) {
        guard hasActiveConversation else { return }

        let resolvedTitle: String = {
            // 1. Highest priority: diary/event summary with leading time stripped
            if let preferredTitle, !preferredTitle.isEmpty {
                let shortSummary = DiaryEntry.stripLeadingTimePrefix(
                    from: preferredTitle,
                    shootingTime: sessionMemory.confirmedTime
                )
                return shortSummary.isEmpty ? preferredTitle : shortSummary
            }
            // 2. Concise key fact summary from AI memory notes
            if let firstFact = sessionMemory.keyFacts.first(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
                let trimmedFact = firstFact.trimmingCharacters(in: .whitespacesAndNewlines)
                return String(trimmedFact.prefix(16))
            }
            // 3. Location + memory summary (without date crowding the front)
            if !sessionMemory.confirmedLocation.isEmpty {
                return L("\(sessionMemory.confirmedLocation)回忆", "Memories at \(sessionMemory.confirmedLocation)")
            }
            // 4. First user message excerpt
            if let firstUser = messages.first(where: { $0.role == .user }) {
                return String(firstUser.text.prefix(24))
            }
            return confirmedPhotos.count > 1
                ? L("分享了 \(confirmedPhotos.count) 张照片", "Shared \(confirmedPhotos.count) Photos")
                : L("照片回忆对话", "Photo Memory Chat")
        }()

        var faceTagsMap: [String: [PhotoFaceTag]] = [:]
        for photo in confirmedPhotos where !photo.filename.isEmpty && !photo.faceTags.isEmpty {
            faceTagsMap[photo.filename] = photo.faceTags
        }

        let now = Date()
        let record = ChatSessionRecord(
            id: currentSessionID,
            title: resolvedTitle,
            dateText: Self.shortMonthDayFormatter.string(from: now),
            updatedAt: now,
            photoFilenames: confirmedPhotos.map { $0.filename }.filter { !$0.isEmpty },
            photoMetadataList: confirmedPhotos.map { $0.metadata },
            photoFaceTagsByFilename: faceTagsMap,
            messages: messages.filter { !$0.isError },
            memoryNotes: sessionMemory,
            aiQuestionCount: aiQuestionCount,
            generatedDiaryID: currentSessionDiaryID
        )

        if let idx = sessions.firstIndex(where: { $0.id == currentSessionID }) {
            sessions.remove(at: idx)
        }
        sessions.insert(record, at: 0)
        selectedHistoryID = currentSessionID
        syncHistoryItems()
        LocalMemoirStore.saveSessions(sessions)
    }

    private func syncHistoryItems() {
        historyItems = sessions.map { record in
            let cleanTitle = DiaryEntry.stripLeadingTimePrefix(
                from: record.title,
                shootingTime: record.memoryNotes.confirmedTime
            )
            return ChatHistoryItem(
                id: record.id,
                title: cleanTitle.isEmpty ? record.title : cleanTitle,
                dateText: record.dateText
            )
        }
    }
}
