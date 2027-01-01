import Foundation
import UIKit

// MARK: - Errors

enum AIServiceError: LocalizedError {
    case missingAPIKey
    case invalidResponse
    case httpError(Int, String)
    case emptyContent
    case invalidJSON

    var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return LBg("还没有配置好 AI 密钥，请先检查本地配置文件。", "AI API key is not configured yet. Please check your local config.")
        case .invalidResponse, .emptyContent, .invalidJSON:
            return LBg("我刚才走神了一小下，点一下按钮我再帮您想一次哦。", "I lost my train of thought for a second. Tap to try again!")
        case .httpError(let code, _):
            if code == 401 || code == 403 {
                return LBg("AI 连接凭证似乎过期了，请联系家人检查一下密钥配置。", "The AI API credentials may have expired. Please check your key configuration.")
            } else if code == 429 {
                return LBg("现在聊天的人有点多，请稍等几秒钟再试一次哦。", "Things are a little busy right now. Please wait a few seconds and try again.")
            }
            return LBg("网络稍微有点慢，请稍后再试一次哦。", "The network is a bit slow right now. Please try again shortly.")
        }
    }
}

// MARK: - Parsed Outputs

struct AIChatReply {
    let displayText: String
    let extractedMemory: ExtractedMemoryPatch?
    let shouldGenerateDiary: Bool
}

struct ExtractedMemoryPatch: Decodable {
    let time: String?
    let location: String?
    let people: [String]?
    let facts: [String]?
}

struct GeneratedDiaryPayload: Decodable {
    let title: String
    let shootingTime: String
    let location: String
    let paragraphs: [String]
}

struct RevisedDiaryPayload: Decodable {
    let reply: String
    let title: String
    let shootingTime: String
    let location: String
    let paragraphs: [String]
}

struct VoiceInspectionPayload: Decodable {
    let needsClarification: Bool
    let aiQuestion: String
    let suggestedText: String?
}

struct VoiceCorrectionPayload: Decodable {
    let correctedText: String
    let changeSummary: String
    let followUpNote: String?
}

// MARK: - CommandCode AI Service (DeepSeek V4.1 Latest, Default Thinking)

final class CommandCodeAIService {
    static let shared = CommandCodeAIService()

    private let endpointURL = URL(string: "https://api.commandcode.ai/provider/v1/chat/completions")!
    /// CommandCode model ID for "DeepSeek V4.1 Flash (latest)" with native vision & Default thinking.
    private let modelID = "deepseek/deepseek-v4.1-flash"

    private let session: URLSession

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 120
        config.timeoutIntervalForResource = 180
        self.session = URLSession(configuration: config)
    }

    private var apiKey: String {
        let key = (Bundle.main.object(forInfoDictionaryKey: "CommandCodeAPIKey") as? String ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return key
    }

    // MARK: - 1. Initial Photo Analysis & Verification Question

    func analyzeUploadedPhotos(
        images: [UIImage],
        metadataList: [PhotoMetadata],
        existingHistory: [ChatMessage],
        userName: String,
        userGender: UserGender,
        globalFamilySummary: String = "",
        faceTagsSummary: String = ""
    ) async throws -> AIChatReply {
        let exifSummary = PhotoMetadata.combinedSummary(from: metadataList)
        let systemPrompt = AISkills.photoInitialPrompt(
            userName: userName,
            userGender: userGender,
            exifSummary: exifSummary,
            photoCount: images.count,
            globalFamilySummary: globalFamilySummary,
            faceTagsSummary: faceTagsSummary
        )

        var apiMessages: [[String: Any]] = [
            ["role": "system", "content": systemPrompt]
        ]

        // Include brief prior turns if user already chatted before uploading photos
        for msg in existingHistory.suffix(6) where msg.role == .user || msg.role == .assistant {
            apiMessages.append([
                "role": msg.role == .user ? "user" : "assistant",
                "content": msg.text
            ])
        }

        var contentBlocks: [[String: Any]] = [
            [
                "type": "text",
                "text": images.count == 1
                    ? LBg("我刚上传了这张照片，请帮我看看细节，先核对或问问拍摄时间和地点吧。", "I just uploaded this photo. Take a look and ask me a warm question about the time, place, or story behind it.")
                    : LBg("我刚上传了这 \(images.count) 张照片，请帮我看看细节，先核对或问问拍摄时间和地点吧。", "I just uploaded these \(images.count) photos. Take a look and ask me a warm question about the time, place, or story behind them.")
            ]
        ]

        // Attach up to 4 downscaled images to keep upload fast & token usage sensible
        for image in images.prefix(4) {
            if let dataURL = Self.encodeImageForAPI(image) {
                contentBlocks.append([
                    "type": "image_url",
                    "image_url": ["url": dataURL]
                ])
            }
        }

        apiMessages.append([
            "role": "user",
            "content": contentBlocks
        ])

        let rawContent = try await sendChatCompletion(messages: apiMessages)
        return Self.parseChatReply(rawContent)
    }

    // MARK: - 2. Multi-Turn Follow-Up Chat

    func sendConversationTurn(
        messages: [ChatMessage],
        photos: [UIImage],
        knownMemory: SessionMemoryNotes,
        aiTurnNumber: Int,
        userName: String,
        globalFamilySummary: String = "",
        faceTagsSummary: String = ""
    ) async throws -> AIChatReply {
        let systemPrompt = AISkills.memoryFollowUpPrompt(
            userName: userName,
            knownMemory: knownMemory,
            aiTurnNumber: aiTurnNumber,
            hasPhotos: !photos.isEmpty,
            globalFamilySummary: globalFamilySummary,
            faceTagsSummary: faceTagsSummary
        )

        var apiMessages: [[String: Any]] = [
            ["role": "system", "content": systemPrompt]
        ]

        // Include photo context once at the beginning of conversation if photos exist
        if !photos.isEmpty {
            var photoBlocks: [[String: Any]] = [
                ["type": "text", "text": LBg("以下是本次对话围绕的照片（供你回顾画面细节）：", "Here are the photos we are talking about (for visual reference):")]
            ]
            for image in photos.prefix(3) {
                if let dataURL = Self.encodeImageForAPI(image, maxDimension: 768, quality: 0.65) {
                    photoBlocks.append([
                        "type": "image_url",
                        "image_url": ["url": dataURL]
                    ])
                }
            }
            apiMessages.append(["role": "user", "content": photoBlocks])
        }

        // Add recent dialogue turns cleanly
        let dialogueTurns = messages.filter { $0.role == .user || $0.role == .assistant }.suffix(16)
        for msg in dialogueTurns {
            apiMessages.append([
                "role": msg.role == .user ? "user" : "assistant",
                "content": msg.text
            ])
        }

        let rawContent = try await sendChatCompletion(messages: apiMessages)
        return Self.parseChatReply(rawContent)
    }

    // MARK: - 3. Generate Memoir Diary (Title + Paragraphs)

    func generateDiary(
        messages: [ChatMessage],
        knownMemory: SessionMemoryNotes,
        photoCount: Int,
        userName: String,
        faceTagsSummary: String = ""
    ) async throws -> GeneratedDiaryPayload {
        let isEn = AppLanguageSettings.currentLanguage.isEnglish
        let todayText = (isEn ? Self.englishDateFormatter : Self.chineseDateFormatter).string(from: Date())
        let systemPrompt = AISkills.diaryGenerationPrompt(
            userName: userName,
            knownMemory: knownMemory,
            photoCount: photoCount,
            todayDateText: todayText,
            faceTagsSummary: faceTagsSummary
        )

        let transcript = messages
            .filter { $0.role == .user || $0.role == .assistant }
            .map { ($0.role == .user ? "\(userName): " : LBg("陪伴助手：", "Companion: ")) + $0.text }
            .joined(separator: "\n")

        let apiMessages: [[String: Any]] = [
            ["role": "system", "content": systemPrompt],
            ["role": "user", "content": LBg("以下是本次完整聊天记录，请据此生成日记 JSON：\n\n\(transcript)", "Here is the complete conversation transcript. Please generate the diary JSON:\n\n\(transcript)")]
        ]

        let rawContent = try await sendChatCompletion(messages: apiMessages)
        guard let jsonData = Self.extractJSONObjectData(from: rawContent),
              let payload = try? JSONDecoder().decode(GeneratedDiaryPayload.self, from: jsonData) else {
            throw AIServiceError.invalidJSON
        }
        return payload
    }

    // MARK: - 4. Revise Existing Diary from Bottom AI Box

    func reviseDiary(
        currentDiary: DiaryEntry,
        instruction: String,
        userName: String
    ) async throws -> RevisedDiaryPayload {
        let systemPrompt = AISkills.diaryRevisionPrompt(
            userName: userName,
            currentDiary: currentDiary
        )

        let apiMessages: [[String: Any]] = [
            ["role": "system", "content": systemPrompt],
            ["role": "user", "content": LBg("我的修改要求是：\(instruction)", "My requested changes: \(instruction)")]
        ]

        let rawContent = try await sendChatCompletion(messages: apiMessages)
        guard let jsonData = Self.extractJSONObjectData(from: rawContent),
              let payload = try? JSONDecoder().decode(RevisedDiaryPayload.self, from: jsonData) else {
            throw AIServiceError.invalidJSON
        }
        return payload
    }

    // MARK: - 5A. Proactively Inspect Voice Transcript & Ask Clarifying Question

    func inspectVoiceTranscript(
        transcript: String,
        recentContext: String,
        knownMemory: SessionMemoryNotes,
        userName: String,
        globalFamilySummary: String = ""
    ) async throws -> VoiceInspectionPayload {
        let systemPrompt = AISkills.voiceTranscriptInspectionPrompt(
            transcript: transcript,
            recentContext: recentContext,
            knownMemory: knownMemory,
            userName: userName,
            globalFamilySummary: globalFamilySummary
        )

        let apiMessages: [[String: Any]] = [
            ["role": "system", "content": systemPrompt],
            ["role": "user", "content": LBg("请检查刚才这段语音识别文字，用温柔口吻向我核对或提问，直接返回 JSON。", "Please review the speech transcript above and ask a gentle check-in question. Return JSON only.")]
        ]

        let rawContent = try await sendChatCompletion(messages: apiMessages)
        guard let jsonData = Self.extractJSONObjectData(from: rawContent),
              let payload = try? JSONDecoder().decode(VoiceInspectionPayload.self, from: jsonData) else {
            throw AIServiceError.invalidJSON
        }
        return payload
    }

    // MARK: - 5B. Correct Voice Transcript from Spoken Answer / Instruction

    func correctVoiceTranscript(
        originalText: String,
        correctionInstruction: String,
        previousAIQuestion: String? = nil,
        userName: String
    ) async throws -> VoiceCorrectionPayload {
        let systemPrompt = AISkills.voiceTranscriptCorrectionPrompt(
            originalText: originalText,
            correctionInstruction: correctionInstruction,
            previousAIQuestion: previousAIQuestion,
            userName: userName
        )

        let apiMessages: [[String: Any]] = [
            ["role": "system", "content": systemPrompt],
            ["role": "user", "content": LBg("请帮我把这段语音文字按要求修改准确，直接返回 JSON。", "Please update the transcript accurately based on my correction. Return JSON only.")]
        ]

        let rawContent = try await sendChatCompletion(messages: apiMessages)
        guard let jsonData = Self.extractJSONObjectData(from: rawContent),
              let payload = try? JSONDecoder().decode(VoiceCorrectionPayload.self, from: jsonData) else {
            throw AIServiceError.invalidJSON
        }
        return payload
    }

    // MARK: - 6. Keepsake Memoir Book Foreword (Pure Text)

    func generateMemoirBookForeword(
        userName: String,
        bookTitle: String,
        diarySummaries: [String]
    ) async throws -> String {
        let systemPrompt = AISkills.memoirBookForewordPrompt(
            userName: userName,
            bookTitle: bookTitle,
            diarySummaries: diarySummaries
        )
        let apiMessages: [[String: Any]] = [
            ["role": "system", "content": systemPrompt],
            ["role": "user", "content": LBg("请为这本回忆册撰写一段温暖朴素的卷首序言。", "Please write a warm, heartfelt foreword for this keepsake memoir book.")]
        ]
        let rawContent = try await sendChatCompletion(messages: apiMessages)
        return rawContent
            .replacingOccurrences(of: "**", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Core HTTP Request (Default Thinking Intensity)

    private func sendChatCompletion(messages: [[String: Any]]) async throws -> String {
        let key = apiKey
        guard !key.isEmpty, !key.hasPrefix("$(") else {
            throw AIServiceError.missingAPIKey
        }

        var request = URLRequest(url: endpointURL)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")

        // Use Default thinking effort (no custom reasoning_effort override)
        let body: [String: Any] = [
            "model": modelID,
            "messages": messages,
            "stream": false
        ]

        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw AIServiceError.invalidResponse
        }

        guard (200...299).contains(http.statusCode) else {
            let errText = String(data: data, encoding: .utf8) ?? ""
            throw AIServiceError.httpError(http.statusCode, errText)
        }

        let decoded = try JSONDecoder().decode(ChatCompletionResponse.self, from: data)
        guard let content = decoded.choices.first?.message.content?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !content.isEmpty else {
            throw AIServiceError.emptyContent
        }

        return content
    }

    // MARK: - Helpers

    private static let chineseDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh-CN")
        f.dateFormat = "yyyy年M月d日"
        return f
    }()

    private static let englishDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.dateFormat = "MMMM d, yyyy"
        return f
    }()

    /// Resizes image proportionally and encodes to base64 JPEG data URL for fast, low-token vision calls.
    private static func encodeImageForAPI(
        _ image: UIImage,
        maxDimension: CGFloat = 1024,
        quality: CGFloat = 0.72
    ) -> String? {
        let size = image.size
        let longest = max(size.width, size.height)
        let targetImage: UIImage

        if longest > maxDimension, longest > 0 {
            let scale = maxDimension / longest
            let newSize = CGSize(width: floor(size.width * scale), height: floor(size.height * scale))
            let renderer = UIGraphicsImageRenderer(size: newSize)
            targetImage = renderer.image { _ in
                image.draw(in: CGRect(origin: .zero, size: newSize))
            }
        } else {
            targetImage = image
        }

        guard let jpeg = targetImage.jpegData(compressionQuality: quality) else { return nil }
        return "data:image/jpeg;base64,\(jpeg.base64EncodedString())"
    }

    /// Strips the hidden `[[MEM:{...}]]` and `[[ACTION:GENERATE_DIARY]]` tags from the displayed reply.
    static func parseChatReply(_ raw: String) -> AIChatReply {
        var working = raw
        var patch: ExtractedMemoryPatch? = nil
        var shouldGenerateDiary = false

        if working.contains("[[ACTION:GENERATE_DIARY]]") {
            shouldGenerateDiary = true
            working = working.replacingOccurrences(of: "[[ACTION:GENERATE_DIARY]]", with: "")
        }

        var displayText = working

        if let startRange = working.range(of: "[[MEM:") {
            let afterStart = working[startRange.upperBound...]
            if let endRange = afterStart.range(of: "]]") {
                let jsonString = String(afterStart[..<endRange.lowerBound])
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if let data = jsonString.data(using: .utf8) {
                    patch = try? JSONDecoder().decode(ExtractedMemoryPatch.self, from: data)
                }
                let before = String(working[..<startRange.lowerBound])
                let after = String(afterStart[endRange.upperBound...])
                displayText = (before + after).trimmingCharacters(in: .whitespacesAndNewlines)
            } else {
                // Incomplete tag fallback: still strip from visible text
                displayText = String(working[..<startRange.lowerBound])
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }

        // Clean any accidental markdown emphasis so text looks soft and natural for elders
        displayText = displayText
            .replacingOccurrences(of: "**", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        return AIChatReply(
            displayText: displayText.isEmpty
                ? (shouldGenerateDiary
                   ? LBg("好嘞，我这就把您的回忆整理成日记，马上就好～", "Sure thing! I'll put your memories together into a diary right away.")
                   : raw)
                : displayText,
            extractedMemory: patch,
            shouldGenerateDiary: shouldGenerateDiary
        )
    }

    /// Extracts the first top-level JSON object from an LLM response (even if wrapped in code fences).
    static func extractJSONObjectData(from raw: String) -> Data? {
        var cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("```") {
            if let firstNewline = cleaned.firstIndex(of: "\n") {
                cleaned = String(cleaned[cleaned.index(after: firstNewline)...])
            }
            if let lastFence = cleaned.range(of: "```", options: .backwards) {
                cleaned = String(cleaned[..<lastFence.lowerBound])
            }
            cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        guard let firstBrace = cleaned.firstIndex(of: "{"),
              let lastBrace = cleaned.lastIndex(of: "}") ,
              firstBrace <= lastBrace else {
            return nil
        }

        let jsonSubstring = String(cleaned[firstBrace...lastBrace])
        return jsonSubstring.data(using: .utf8)
    }
}

// MARK: - OpenAI-Compatible Response Decodables

private struct ChatCompletionResponse: Decodable {
    let choices: [Choice]

    struct Choice: Decodable {
        let message: Message
    }

    struct Message: Decodable {
        let content: String?
    }
}
