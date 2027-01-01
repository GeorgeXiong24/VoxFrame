import SwiftUI
import Photos

/// Calm, understated inspiration card displayed beneath the home greeting in MainChatView.
/// Offers two effortless icebreakers without crowding the warm paper screen:
/// 1. "尘封老照片" — locally discovered unchatted old photos from the elder's album
/// 2. "年代话匣子" — photo-free nostalgic life prompts so elders can always start chatting immediately!
struct HomeInspirationCardView: View {
    @Bindable var discovery: AlbumMemoryDiscoveryService
    let chattedAssetIDs: [String]
    let onSelectDiscoveredPhoto: (DiscoveredAlbumPhoto) -> Void
    let onSelectTopic: (EraTopicPrompt) -> Void

    @State private var activeTab: InspirationTab = .albumTreasure
    private var fontSettings: AppFontSettings { AppFontSettings.shared }

    enum InspirationTab {
        case albumTreasure
        case eraTopic
    }

    private var hasAlbumPhotoReady: Bool {
        discovery.currentDiscoveredPhoto != nil
    }

    var body: some View {
        VStack(spacing: 10) {
            // Subtle calm segmented switch + "换一换" button
            HStack(spacing: 6) {
                tabPill(title: L("尘封老照片", "Old Photos"), icon: "photo.stack", tab: .albumTreasure)
                tabPill(title: L("年代话匣子", "Topics"), icon: "sparkles", tab: .eraTopic)

                Spacer(minLength: 4)

                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    withAnimation(.spring(response: 0.30, dampingFraction: 0.84)) {
                        if activeTab == .albumTreasure && hasAlbumPhotoReady {
                            discovery.showNextPhoto()
                        } else {
                            discovery.showNextTopic()
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 12.5, weight: .semibold))
                        Text(L("换一个", "Next"))
                            .font(.system(size: 13.5, weight: .semibold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(AppTheme.accent)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(AppTheme.accentSoftFill)
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .fixedSize(horizontal: true, vertical: false)
            }

            if activeTab == .albumTreasure {
                albumTreasureCard
            } else {
                eraTopicCard
            }
        }
        .padding(14)
        .background(AppTheme.cardSurface)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(AppTheme.cardBorder, lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.045), radius: 12, x: 0, y: 4)
        .onAppear {
            discovery.refreshIfAuthorized(excluding: chattedAssetIDs)
            // If photo access hasn't been granted yet, show Era Topics right away so the card is immediately useful
            if discovery.authorizationStatus != .authorized && discovery.authorizationStatus != .limited {
                activeTab = .eraTopic
            }
        }
    }

    private func tabPill(title: String, icon: String, tab: InspirationTab) -> some View {
        let isSelected = activeTab == tab
        return Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                activeTab = tab
            }
            if tab == .albumTreasure {
                discovery.refreshIfAuthorized(excluding: chattedAssetIDs)
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                Text(title)
                    .font(.system(size: 13.5, weight: isSelected ? .bold : .medium, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
            }
            .foregroundStyle(isSelected ? .white : AppTheme.secondaryText)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(isSelected ? AppTheme.accent : AppTheme.surfaceMuted)
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var albumTreasureCard: some View {
        if let photo = discovery.currentDiscoveredPhoto {
            Button {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                onSelectDiscoveredPhoto(photo)
            } label: {
                HStack(spacing: 13) {
                    Image(uiImage: photo.thumbnail)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 74, height: 74)
                        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 13, style: .continuous)
                                .strokeBorder(AppTheme.subtleBorder, lineWidth: 0.9)
                        )

                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 6) {
                            Text(photo.yearBadgeText)
                                .font(.system(size: 13, weight: .bold, design: .rounded))
                                .foregroundStyle(AppTheme.accent)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(AppTheme.accentSoftFill)
                                .clipShape(Capsule())

                            if photo.isOnThisDay {
                                Text(L("往年此时", "This Month"))
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(Color(red: 0.16, green: 0.58, blue: 0.34))
                                    .lineLimit(1)
                            }
                        }

                        Text(photo.subtitleText)
                            .font(.system(size: fontSettings.scaled(15.5), weight: .semibold))
                            .foregroundStyle(AppTheme.primaryText)
                            .multilineTextAlignment(.leading)
                            .lineLimit(2)
                    }

                    Spacer(minLength: 2)

                    Image(systemName: "chevron.right")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(AppTheme.accent.opacity(0.8))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        } else if discovery.isScanning {
            HStack(spacing: 10) {
                ProgressView()
                    .tint(AppTheme.accent)
                Text(L("正在帮您从相册里寻找还没聊过的老照片...", "Finding unchatted old photos in your album..."))
                    .font(.system(size: 15))
                    .foregroundStyle(AppTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
            }
            .padding(.vertical, 14)
        } else {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(AppTheme.accentSoftFill)
                        .frame(width: 52, height: 52)
                    Image(systemName: "photo.on.rectangle.angled")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(AppTheme.accent)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(L("帮您从相册里挑老照片", "Discover Old Photos"))
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .foregroundStyle(AppTheme.primaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    Text(L("自动跳过微信截图，只翻出珍贵的往年留影", "Skips screenshots to surface cherished past moments"))
                        .font(.system(size: 13.5))
                        .foregroundStyle(AppTheme.secondaryText)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 4)

                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    discovery.requestAccessAndScan(excluding: chattedAssetIDs)
                } label: {
                    Text(L("去寻宝", "Explore"))
                        .font(.system(size: 14.5, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 8)
                        .background(AppTheme.accent)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.vertical, 4)
        }
    }

    private var eraTopicCard: some View {
        let topic = discovery.currentTopic
        return Button {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            onSelectTopic(topic)
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Text(topic.eraBadge)
                            .font(.system(size: 12.5, weight: .bold, design: .rounded))
                            .foregroundStyle(AppTheme.accent)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(AppTheme.accentSoftFill)
                            .clipShape(Capsule())

                        Text(L("没照片也能直接聊", "No photo needed"))
                            .font(.system(size: 12.5))
                            .foregroundStyle(AppTheme.secondaryText)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }

                    Text(topic.title)
                        .font(.system(size: fontSettings.scaled(17.5), weight: .bold, design: .rounded))
                        .foregroundStyle(AppTheme.primaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)

                    Text(topic.subtitle)
                        .font(.system(size: fontSettings.scaled(14)))
                        .foregroundStyle(AppTheme.secondaryText)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 4)

                VStack(spacing: 3) {
                    Image(systemName: "bubble.left.and.text.bubble.right.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white)
                    Text(L("开聊", "Chat"))
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .frame(width: 54, height: 54)
                .background(AppTheme.accentGradient)
                .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
