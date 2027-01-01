import Foundation
import SwiftUI
import Observation
import os

// MARK: - Supported App Languages

enum AppLanguage: String, CaseIterable, Identifiable, Sendable {
    case chinese = "zh"
    case english = "en"

    var id: String { rawValue }

    /// Native self-name shown in the language picker.
    var nativeDisplayName: String {
        switch self {
        case .chinese: return "中文"
        case .english: return "English"
        }
    }

    var localeIdentifier: String {
        switch self {
        case .chinese: return "zh-CN"
        case .english: return "en-US"
        }
    }

    var locale: Locale {
        Locale(identifier: localeIdentifier)
    }

    var isEnglish: Bool {
        self == .english
    }
}

// MARK: - Thread-Safe Language Snapshot (for Background Services & Generators)

private final class LanguageSnapshotBox: Sendable {
    private let lock = OSAllocatedUnfairLock<AppLanguage>(initialState: {
        let saved = UserDefaults.standard.string(forKey: AppLanguageSettings.defaultsKey) ?? ""
        return AppLanguage(rawValue: saved) ?? .chinese
    }())

    var current: AppLanguage {
        get { lock.withLock { $0 } }
        set { lock.withLock { $0 = newValue } }
    }
}

// MARK: - Observable Global Language Settings

@Observable
@MainActor
final class AppLanguageSettings {
    static let shared = AppLanguageSettings()
    nonisolated static let defaultsKey = "pcm_app_language_v1"
    nonisolated private static let snapshot = LanguageSnapshotBox()

    /// Thread-safe read of the active language for non-MainActor services, errors, and PDF/video generators.
    nonisolated static var currentLanguage: AppLanguage {
        snapshot.current
    }

    /// Reactive language state observed by SwiftUI views.
    var language: AppLanguage {
        didSet {
            guard language != oldValue else { return }
            Self.snapshot.current = language
            UserDefaults.standard.set(language.rawValue, forKey: Self.defaultsKey)
            TextToSpeechService.shared.stop()
        }
    }

    var isEnglish: Bool {
        language == .english
    }

    private init() {
        let saved = UserDefaults.standard.string(forKey: Self.defaultsKey) ?? ""
        let initial = AppLanguage(rawValue: saved) ?? .chinese
        self.language = initial
        Self.snapshot.current = initial
    }

    func setLanguage(_ newLanguage: AppLanguage) {
        language = newLanguage
    }
}

// MARK: - Concise Localization Helpers

/// Reactive localization helper for SwiftUI Views and `@MainActor` code.
/// Reading `AppLanguageSettings.shared.language` registers an Observation dependency
/// so every active screen updates immediately when the user switches language.
@MainActor
func L(_ zh: String, _ en: String) -> String {
    AppLanguageSettings.shared.language == .english ? en : zh
}

/// Thread-safe localization helper for non-MainActor services, errors, and background generators.
nonisolated func LBg(_ zh: String, _ en: String) -> String {
    AppLanguageSettings.currentLanguage == .english ? en : zh
}

extension String {
    /// Returns true if the string contains any CJK Unified Ideographs.
    var containsCJK: Bool {
        range(of: #"[\p{Han}]"#, options: .regularExpression) != nil
    }
}
