import Foundation
import UIKit

/// Local on-device storage for original photos, chat sessions, diaries, and generated `.pdf` files.
enum LocalMemoirStore {
    private static var documentsDir: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
    }

    static var mediaDir: URL {
        let dir = documentsDir.appendingPathComponent("MemoirMedia", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static var voicesDir: URL {
        let dir = mediaDir.appendingPathComponent("Voices", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static var videosDir: URL {
        let dir = documentsDir.appendingPathComponent("MemoirVideos", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static var diariesDir: URL {
        let dir = documentsDir.appendingPathComponent("Diaries", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private static var sessionsFileURL: URL {
        documentsDir.appendingPathComponent("pcm_sessions_v1.json")
    }

    private static var diariesFileURL: URL {
        documentsDir.appendingPathComponent("pcm_diaries_v1.json")
    }

    private static var globalMemoryFileURL: URL {
        documentsDir.appendingPathComponent("pcm_global_memory_v1.json")
    }

    // MARK: - Photos

    static func savePhoto(_ image: UIImage, id: UUID = UUID()) -> String {
        let filename = "photo_\(id.uuidString).jpg"
        let url = mediaDir.appendingPathComponent(filename)
        if let data = image.jpegData(compressionQuality: 0.90) {
            try? data.write(to: url, options: .atomic)
        }
        return filename
    }

    static func loadPhoto(filename: String) -> UIImage? {
        let url = mediaDir.appendingPathComponent(filename)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return UIImage(data: data)
    }

    // MARK: - Original Elder Voice Clips (.m4a)

    static func voiceURL(for filename: String) -> URL {
        voicesDir.appendingPathComponent(filename)
    }

    /// Moves or copies a temporary recorded `.m4a` voice clip into permanent local storage.
    static func persistVoiceClip(from tempURL: URL, id: UUID = UUID()) -> String? {
        guard FileManager.default.fileExists(atPath: tempURL.path) else { return nil }
        let ext = tempURL.pathExtension.isEmpty ? "m4a" : tempURL.pathExtension
        let filename = "voice_\(id.uuidString).\(ext)"
        let destination = voiceURL(for: filename)
        do {
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.copyItem(at: tempURL, to: destination)
            try? FileManager.default.removeItem(at: tempURL)
            return filename
        } catch {
            return nil
        }
    }

    static func removeVoiceClip(filename: String) {
        guard !filename.isEmpty else { return }
        let url = voiceURL(for: filename)
        try? FileManager.default.removeItem(at: url)
    }

    // MARK: - Exported Video Postcards (.mp4)

    static func makeVideoURL(for title: String, diaryID: UUID) -> URL {
        let base = PDFDiaryGenerator.sanitizedFilename(from: title)
        let shortTag = String(diaryID.uuidString.prefix(4))
        return videosDir.appendingPathComponent("\(base)_\(shortTag).mp4")
    }

    // MARK: - Global Memory Book JSON

    static func loadGlobalMemory() -> GlobalMemoryBook {
        guard let data = try? Data(contentsOf: globalMemoryFileURL) else { return GlobalMemoryBook() }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode(GlobalMemoryBook.self, from: data)) ?? GlobalMemoryBook()
    }

    static func saveGlobalMemory(_ book: GlobalMemoryBook) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted]
        if let data = try? encoder.encode(book) {
            try? data.write(to: globalMemoryFileURL, options: .atomic)
        }
    }

    // MARK: - Diary PDF Documents

    static func pdfURL(for filename: String) -> URL {
        diariesDir.appendingPathComponent(filename)
    }

    static func makeUniquePDFFilename(for title: String, diaryID: UUID) -> String {
        let base = PDFDiaryGenerator.sanitizedFilename(from: title)
        let candidate = "\(base).pdf"
        let candidateURL = diariesDir.appendingPathComponent(candidate)
        if !FileManager.default.fileExists(atPath: candidateURL.path) {
            return candidate
        }
        let shortTag = String(diaryID.uuidString.prefix(4))
        return "\(base)_\(shortTag).pdf"
    }

    static func removeDocument(filename: String) {
        let url = diariesDir.appendingPathComponent(filename)
        try? FileManager.default.removeItem(at: url)
    }

    // MARK: - Sessions JSON

    static func loadSessions() -> [ChatSessionRecord] {
        guard let data = try? Data(contentsOf: sessionsFileURL) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([ChatSessionRecord].self, from: data)) ?? []
    }

    static func saveSessions(_ sessions: [ChatSessionRecord]) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted]
        if let data = try? encoder.encode(sessions) {
            try? data.write(to: sessionsFileURL, options: .atomic)
        }
    }

    // MARK: - Diaries JSON

    static func loadDiaries() -> [DiaryEntry] {
        guard let data = try? Data(contentsOf: diariesFileURL) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([DiaryEntry].self, from: data)) ?? []
    }

    static func saveDiaries(_ diaries: [DiaryEntry]) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted]
        if let data = try? encoder.encode(diaries) {
            try? data.write(to: diariesFileURL, options: .atomic)
        }
    }
}
