import SwiftUI

struct SidebarDrawerView: View {
    @Bindable var appState: AppState
    /// Interactive drag translation while opening from the left edge or closing
    var interactiveOffset: CGFloat = 0

    var body: some View {
        GeometryReader { geo in
            // 4/5 (80%) to 5/6 (83.3%) of screen width
            let drawerWidth = geo.size.width * 0.82
            let baseOffset: CGFloat = appState.isSidebarOpen ? 0 : -drawerWidth
            let clampedOffset = min(0, max(-drawerWidth, baseOffset + interactiveOffset))
            let progress = max(0, min(1, 1 + (clampedOffset / drawerWidth)))

            ZStack(alignment: .leading) {
                // Dimmed backdrop
                if progress > 0.001 {
                    Color.black
                        .opacity(0.34 * progress)
                        .ignoresSafeArea()
                        .onTapGesture {
                            closeSidebar()
                        }
                }

                // Drawer Panel
                ZStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 0) {
                        // Top Diary Button ("日记")
                        diaryButton
                            .padding(.horizontal, 20)
                            .padding(.top, 14)
                            .padding(.bottom, 18)

                        // History Section Header
                        HStack {
                            Text("历史记录")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(AppTheme.secondaryText)

                            Spacer()

                            Button {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                appState.startNewConversation()
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "plus")
                                        .font(.system(size: 12, weight: .bold))
                                    Text("新对话")
                                        .font(.system(size: 13, weight: .semibold))
                                }
                                .foregroundStyle(AppTheme.accent)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(AppTheme.accentSoftFill)
                                .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 22)
                        .padding(.bottom, 10)

                        // Scrollable History List (Title + Date M/d) or Empty State
                        if appState.historyItems.isEmpty {
                            VStack(spacing: 10) {
                                Spacer()
                                Image(systemName: "clock.arrow.circlepath")
                                    .font(.system(size: 28, weight: .light))
                                    .foregroundStyle(AppTheme.secondaryText.opacity(0.45))
                                Text("暂无历史对话")
                                    .font(.system(size: 15))
                                    .foregroundStyle(AppTheme.secondaryText.opacity(0.75))
                                Spacer()
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.bottom, 112)
                        } else {
                            ScrollView(.vertical, showsIndicators: false) {
                                LazyVStack(spacing: 6) {
                                    ForEach(appState.historyItems) { item in
                                        historyRow(item)
                                    }
                                }
                                .padding(.horizontal, 14)
                                .padding(.top, 2)
                                // Extra bottom padding so the final item can also scroll cleanly above the user bar
                                .padding(.bottom, 112)
                            }
                        }
                    }

                    // Bottom Pinned User Profile with Smooth Surrounding Fade / Soft Dimming
                    bottomUserProfileOverlay
                }
                .frame(width: drawerWidth)
                .frame(maxHeight: .infinity)
                .background(AppTheme.sidebarBackground.ignoresSafeArea())
                .shadow(color: Color.black.opacity(0.18 * progress), radius: 26, x: 8, y: 0)
                .offset(x: clampedOffset)
            }
            .allowsHitTesting(appState.isSidebarOpen || interactiveOffset > 0)
        }
    }

    // MARK: - Top "日记" Button

    private var diaryButton: some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) {
                appState.showDiaryView = true
            }
        } label: {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(AppTheme.accentGradient)
                        .frame(width: 44, height: 44)
                    Image(systemName: "book.closed.fill")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(.white)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("日记")
                        .font(.system(size: 19, weight: .bold, design: .rounded))
                        .foregroundStyle(AppTheme.primaryText)
                    Text("回顾珍藏的回忆日记")
                        .font(.system(size: 12))
                        .foregroundStyle(AppTheme.secondaryText)
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(AppTheme.secondaryText.opacity(0.75))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(AppTheme.cardSurface)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(AppTheme.subtleBorder, lineWidth: 1)
            )
            .shadow(color: AppTheme.primaryText.opacity(0.05), radius: 10, x: 0, y: 4)
        }
        .buttonStyle(ScalePressButtonStyle())
    }

    // MARK: - History Row

    private func historyRow(_ item: ChatHistoryItem) -> some View {
        let isSelected = appState.selectedHistoryID == item.id

        return Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            appState.selectedHistoryID = item.id
            closeSidebar()
        } label: {
            HStack(spacing: 12) {
                Text(item.title)
                    .font(.system(size: 16, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(AppTheme.primaryText)
                    .lineLimit(1)

                Spacer(minLength: 8)

                Text(item.dateText)
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(AppTheme.secondaryText)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 13)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(isSelected ? AppTheme.accentSoftFill : Color.clear)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Bottom User Profile + Soft Dimming Halo

    private var bottomUserProfileOverlay: some View {
        ZStack(alignment: .bottom) {
            // Soft, comfortable gradual dimming veil so overlapping history items never clash
            LinearGradient(
                stops: [
                    .init(color: AppTheme.sidebarBackground.opacity(0.0), location: 0.0),
                    .init(color: AppTheme.sidebarBackground.opacity(0.55), location: 0.28),
                    .init(color: Color(red: 0.925, green: 0.900, blue: 0.865).opacity(0.92), location: 0.62),
                    .init(color: Color(red: 0.895, green: 0.865, blue: 0.825).opacity(0.98), location: 1.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 152)
            .allowsHitTesting(false)

            // Tappable User Profile Box -> opens smooth Profile Edit Pop-up
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                withAnimation(.spring(response: 0.44, dampingFraction: 0.84)) {
                    appState.showProfileEditor = true
                }
            } label: {
                HStack(spacing: 14) {
                    userAvatarView

                    VStack(alignment: .leading, spacing: 2) {
                        Text(appState.userProfile.displayName)
                            .font(.system(size: 18, weight: .bold, design: .rounded))
                            .foregroundStyle(AppTheme.primaryText)
                            .lineLimit(1)

                        Text("\(appState.userProfile.gender.rawValue) · 点击编辑资料")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(AppTheme.secondaryText)
                    }

                    Spacer()

                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(AppTheme.secondaryText.opacity(0.75))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(Color(red: 0.905, green: 0.878, blue: 0.840).opacity(0.76))
                        .shadow(color: Color(red: 0.20, green: 0.16, blue: 0.12).opacity(0.10), radius: 16, x: 0, y: 2)
                )
            }
            .buttonStyle(ScalePressButtonStyle())
            .padding(.horizontal, 14)
            .padding(.bottom, 16)
        }
    }

    @ViewBuilder
    private var userAvatarView: some View {
        if let avatar = appState.userProfile.avatarImage {
            Image(uiImage: avatar)
                .resizable()
                .scaledToFill()
                .frame(width: 48, height: 48)
                .clipShape(Circle())
                .overlay(
                    Circle()
                        .stroke(Color.white.opacity(0.9), lineWidth: 2)
                )
                .shadow(color: Color.black.opacity(0.10), radius: 6, y: 2)
        } else {
            ZStack {
                Circle()
                    .fill(AppTheme.accentGradient)
                    .frame(width: 48, height: 48)
                Text(String(appState.userProfile.displayName.prefix(1)))
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
            }
            .overlay(
                Circle()
                    .stroke(Color.white.opacity(0.9), lineWidth: 2)
            )
            .shadow(color: AppTheme.accent.opacity(0.24), radius: 6, y: 2)
        }
    }

    private func closeSidebar() {
        withAnimation(.spring(response: 0.38, dampingFraction: 0.88)) {
            appState.isSidebarOpen = false
        }
    }
}
