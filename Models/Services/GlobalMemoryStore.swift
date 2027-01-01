import Foundation
import CoreGraphics

// MARK: - Persistent Global Family & Friend Memory Models

/// Represents a recurring family member or close friend remembered across conversations.
struct KnownPersonProfile: Identifiable, Codable, Equatable {
    let id: UUID
    var displayName: String
    var relationshipHint: String
    var mentionCount: Int
    var lastMentionedAt: Date

    init(
        id: UUID = UUID(),
        displayName: String,
        relationshipHint: String = "",
        mentionCount: Int = 1,
        lastMentionedAt: Date = Date()
    ) {
        self.id = id
        self.displayName = displayName
        self.relationshipHint = relationshipHint
        self.mentionCount = mentionCount
        self.lastMentionedAt = lastMentionedAt
    }
}

/// Normalized bounding-box face tag on a specific photo (top-left origin 0...1 for SwiftUI overlay rendering).
struct PhotoFaceTag: Identifiable, Codable, Equatable {
    let id: UUID
    /// Normalized rectangle in top-left UI coordinates (x, y, width, height in 0...1).
    var x: Double
    var y: Double
    var width: Double
    var height: Double
    var personName: String

    var normalizedRect: CGRect {
        get { CGRect(x: x, y: y, width: width, height: height) }
        set {
            x = Double(newValue.origin.x)
            y = Double(newValue.origin.y)
            width = Double(newValue.size.width)
            height = Double(newValue.size.height)
        }
    }

    var midX: Double {
        x + width * 0.5
    }

    var isNamed: Bool {
        !personName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    init(
        id: UUID = UUID(),
        normalizedRect: CGRect,
        personName: String = ""
    ) {
        self.id = id
        self.x = Double(normalizedRect.origin.x)
        self.y = Double(normalizedRect.origin.y)
        self.width = Double(normalizedRect.size.width)
        self.height = Double(normalizedRect.size.height)
        self.personName = personName
    }
}

/// A real recorded audio clip of the elder telling their story during conversation.
struct ElderVoiceClip: Identifiable, Codable, Equatable {
    let id: UUID
    let filename: String
    var transcript: String
    let durationSeconds: Double
    let createdAt: Date

    var fileURL: URL {
        LocalMemoirStore.voiceURL(for: filename)
    }

    var fileExists: Bool {
        FileManager.default.fileExists(atPath: fileURL.path)
    }

    init(
        id: UUID = UUID(),
        filename: String,
        transcript: String,
        durationSeconds: Double,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.filename = filename
        self.transcript = transcript
        self.durationSeconds = durationSeconds
        self.createdAt = createdAt
    }
}

/// Cross-session persistent elder memory book storing recurring family members, key life chapters,
/// and chatted PHAsset IDs so Home Album Discovery never repeatedly suggests already-chatted photos.
struct GlobalMemoryBook: Codable, Equatable {
    var people: [KnownPersonProfile] = []
    var chattedPhotoAssetIDs: [String] = []
    var updatedAt: Date = Date()

    /// Most frequently / recently mentioned family members for quick-tap name chips during Face Tagging.
    var sortedPeople: [KnownPersonProfile] {
        people.sorted { lhs, rhs in
            if lhs.mentionCount == rhs.mentionCount {
                return lhs.lastMentionedAt > rhs.lastMentionedAt
            }
            return lhs.mentionCount > rhs.mentionCount
        }
    }

    /// Ultra-lean (~60–80 token) prompt snippet injected into DeepSeek prompts.
    var compactFamilyPromptSummary: String {
        let topNames = sortedPeople.prefix(12).map { person -> String in
            let hint = person.relationshipHint.trimmingCharacters(in: .whitespacesAndNewlines)
            return hint.isEmpty ? person.displayName : "\(person.displayName)(\(hint))"
        }
        guard !topNames.isEmpty else { return "" }
        if AppLanguageSettings.currentLanguage.isEnglish {
            return "Frequently mentioned family & friends: \(topNames.joined(separator: ", "))."
        }
        return "长辈平时常提到的亲友有：\(topNames.joined(separator: "、"))。"
    }

    /// Records or increments a family member / friend name cleanly.
    mutating func recordPerson(name rawName: String, relationshipHint: String = "") {
        let cleaned = Self.normalizePersonName(rawName)
        guard !cleaned.isEmpty else { return }

        let now = Date()
        if let idx = people.firstIndex(where: { $0.displayName == cleaned }) {
            people[idx].mentionCount += 1
            people[idx].lastMentionedAt = now
            if people[idx].relationshipHint.isEmpty && !relationshipHint.isEmpty {
                people[idx].relationshipHint = relationshipHint
            }
        } else {
            people.append(
                KnownPersonProfile(
                    displayName: cleaned,
                    relationshipHint: relationshipHint,
                    mentionCount: 1,
                    lastMentionedAt: now
                )
            )
        }

        // Keep top 40 profiles so storage and prompts stay nimble
        if people.count > 40 {
            people = Array(sortedPeople.prefix(40))
        }
        updatedAt = now
    }

    mutating func recordPeople(_ names: [String]) {
        for name in names {
            recordPerson(name: name)
        }
    }

    mutating func markAssetIDsAsChatted(_ ids: [String]) {
        var didChange = false
        for id in ids where !id.isEmpty {
            if !chattedPhotoAssetIDs.contains(id) {
                chattedPhotoAssetIDs.append(id)
                didChange = true
            }
        }
        if chattedPhotoAssetIDs.count > 400 {
            chattedPhotoAssetIDs = Array(chattedPhotoAssetIDs.suffix(400))
        }
        if didChange {
            updatedAt = Date()
        }
    }

    static func normalizePersonName(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        // Strip leading conversational filler if spoken directly like "这是我二舅" -> "二舅" or "this is my uncle" -> "uncle"
        let prefixes = ["这位是我", "这个是我", "这是我", "这位是", "这个是", "这是", "他是", "她是", "叫", "我的"]
        for prefix in prefixes where text.hasPrefix(prefix) && text.count > prefix.count {
            text = String(text.dropFirst(prefix.count))
            break
        }
        let lower = text.lowercased()
        let enPrefixes = ["this is my ", "that is my ", "that's my ", "this is ", "that is ", "that's ", "he is ", "she is ", "it's "]
        for prefix in enPrefixes where lower.hasPrefix(prefix) && text.count > prefix.count {
            text = String(text.dropFirst(prefix.count))
            break
        }
        let punctuation = CharacterSet(charactersIn: "。，、！？!?,.;；：:\"“”'‘’()（） ")
        text = text.trimmingCharacters(in: punctuation)
        let maxLen = text.containsCJK ? 14 : 24
        guard text.count >= 1 && text.count <= maxLen else {
            return String(text.prefix(maxLen)).trimmingCharacters(in: punctuation)
        }
        return text
    }

    /// Formats left-to-right face tags across one or more photos as crystal-clear plain text for DeepSeek.
    static func formatFaceTagsSummary(photoTagsList: [[PhotoFaceTag]]) -> String {
        let isEn = AppLanguageSettings.currentLanguage.isEnglish
        var lines: [String] = []
        for (idx, tags) in photoTagsList.enumerated() {
            let named = tags
                .filter(\.isNamed)
                .sorted { $0.midX < $1.midX }
            guard !named.isEmpty else { continue }
            let namesJoined = named.map(\.personName).joined(separator: isEn ? ", " : "、")
            if photoTagsList.count == 1 {
                lines.append(isEn
                             ? "Tagged people in the photo (left to right): \(namesJoined)."
                             : "照片中长辈已点脸标注的人物（从左到右）：\(namesJoined)。")
            } else {
                lines.append(isEn
                             ? "Tagged people in photo \(idx + 1) (left to right): \(namesJoined)."
                             : "第\(idx + 1)张照片中长辈已标注的人物（从左到右）：\(namesJoined)。")
            }
        }
        return lines.joined(separator: "\n")
    }
}
