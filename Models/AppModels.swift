import SwiftUI
import Observation

// MARK: - Design Tokens

enum AppTheme {
    /// Warm alabaster background gentle on the eyes
    static let background = Color(red: 0.985, green: 0.975, blue: 0.958)
    /// Slightly warmer elevated sidebar surface
    static let sidebarBackground = Color(red: 0.972, green: 0.958, blue: 0.935)
    /// Soft card surface
    static let cardSurface = Color.white
    /// Primary warm sunset orange/amber matching the App Icon
    static let accent = Color(red: 0.90, green: 0.45, blue: 0.18)
    static let accentLight = Color(red: 0.96, green: 0.59, blue: 0.28)
    static let accentSoftFill = Color(red: 0.95, green: 0.50, blue: 0.22).opacity(0.12)
    /// Deep warm ink matching the App Icon's midnight indigo tones
    static let primaryText = Color(red: 0.12, green: 0.16, blue: 0.26)
    static let secondaryText = Color(red: 0.44, green: 0.47, blue: 0.54)
    static let subtleBorder = Color(red: 0.15, green: 0.18, blue: 0.28).opacity(0.08)

    static let accentGradient = LinearGradient(
        colors: [accentLight, accent],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
}

// MARK: - User Profile Models

enum UserGender: String, CaseIterable, Identifiable {
    case male = "男"
    case female = "女"
    case unspecified = "保密"

    var id: String { rawValue }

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

    var displayName: String {
        let trimmed = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "朋友" : trimmed
    }
}

// MARK: - Chat History Model

struct ChatHistoryItem: Identifiable, Equatable {
    let id: UUID
    let title: String
    let dateText: String // 月/日 e.g. "12/13"

    init(id: UUID = UUID(), title: String, dateText: String) {
        self.id = id
        self.title = title
        self.dateText = dateText
    }
}

// MARK: - Confirmed Photo Item

struct PhotoCardItem: Identifiable {
    let id: UUID
    let image: UIImage

    init(id: UUID = UUID(), image: UIImage) {
        self.id = id
        self.image = image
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
}

// MARK: - App State

@Observable
final class AppState {
    // Auth & Onboarding
    var isLoggedIn: Bool = false
    var showProfileSetup: Bool = false
    var showProfileEditor: Bool = false
    var userProfile: UserProfile = UserProfile()

    // Navigation & Sidebar
    var isSidebarOpen: Bool = false
    var showDiaryView: Bool = false
    var historyItems: [ChatHistoryItem] = []
    var selectedHistoryID: UUID? = nil

    // Photo Selection & Confirmation Flow (supports stacked multi-photos)
    var isLoadingPhoto: Bool = false
    var pendingPhoto: UIImage? = nil
    var confirmedPhotos: [PhotoCardItem] = []

    var hasConfirmedPhoto: Bool {
        !confirmedPhotos.isEmpty
    }

    init() {
        let saved = ProfileStorage.load()
        self.isLoggedIn = saved.isLoggedIn
        self.userProfile = saved.profile
    }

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

    func appendConfirmedPhoto(_ image: UIImage) {
        confirmedPhotos.append(PhotoCardItem(image: image))
    }

    func startNewConversation() {
        withAnimation(.spring(response: 0.52, dampingFraction: 0.84)) {
            selectedHistoryID = nil
            confirmedPhotos = []
            pendingPhoto = nil
            isLoadingPhoto = false
            isSidebarOpen = false
        }
    }
}
