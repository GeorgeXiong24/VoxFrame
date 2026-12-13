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

    static let sampleItems: [ChatHistoryItem] = [
        ChatHistoryItem(title: "阳台盛开的君子兰", dateText: "12/13"),
        ChatHistoryItem(title: "外孙女的生日蛋糕", dateText: "12/11"),
        ChatHistoryItem(title: "清晨公园散步的银杏道", dateText: "12/09"),
        ChatHistoryItem(title: "家里那盘红烧排骨", dateText: "12/07"),
        ChatHistoryItem(title: "八十年代的老全家福", dateText: "12/04"),
        ChatHistoryItem(title: "午后晒太阳的小橘猫", dateText: "12/01"),
        ChatHistoryItem(title: "西湖边和老同事的重聚", dateText: "11/28"),
        ChatHistoryItem(title: "第一次自己包的芹菜饺子", dateText: "11/25"),
        ChatHistoryItem(title: "书房里珍藏的老怀表", dateText: "11/21"),
        ChatHistoryItem(title: "重阳节登高拍的晚霞", dateText: "11/18"),
        ChatHistoryItem(title: "老伴年轻时的黑白照", dateText: "11/14"),
        ChatHistoryItem(title: "社区合唱团演出留念", dateText: "11/10"),
        ChatHistoryItem(title: "院子里刚摘的柿子", dateText: "11/06"),
        ChatHistoryItem(title: "夏天去海边吹风的那天", dateText: "11/02")
    ]
}

// MARK: - App State

@Observable
final class AppState {
    // Auth & Onboarding
    var isLoggedIn: Bool = false
    var showProfileSetup: Bool = false
    var userProfile: UserProfile = UserProfile()

    // Navigation & Sidebar
    var isSidebarOpen: Bool = false
    var showDiaryView: Bool = false
    var historyItems: [ChatHistoryItem] = ChatHistoryItem.sampleItems
    var selectedHistoryID: UUID? = nil

    // Photo Selection & Confirmation Flow
    var isLoadingPhoto: Bool = false
    var pendingPhoto: UIImage? = nil
    var confirmedPhoto: UIImage? = nil

    var hasConfirmedPhoto: Bool {
        confirmedPhoto != nil
    }

    func completeProfileSetup(nickname: String, gender: UserGender, avatar: UIImage?) {
        userProfile.nickname = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        userProfile.gender = gender
        userProfile.avatarImage = avatar
        withAnimation(.spring(response: 0.52, dampingFraction: 0.86)) {
            showProfileSetup = false
            isLoggedIn = true
        }
    }

    func startNewConversation() {
        withAnimation(.spring(response: 0.52, dampingFraction: 0.84)) {
            selectedHistoryID = nil
            confirmedPhoto = nil
            pendingPhoto = nil
            isLoadingPhoto = false
            isSidebarOpen = false
        }
    }
}
