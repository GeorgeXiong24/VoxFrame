import SwiftUI

struct DiaryView: View {
    @Bindable var appState: AppState

    var body: some View {
        ZStack {
            AppTheme.background
                .ignoresSafeArea()

            VStack(spacing: 0) {
                // Navigation Bar with Left Back Button returning to Sidebar
                HStack {
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        withAnimation(.spring(response: 0.40, dampingFraction: 0.86)) {
                            appState.showDiaryView = false
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 17, weight: .semibold))
                            Text("返回")
                                .font(.system(size: 17, weight: .medium))
                        }
                        .foregroundStyle(AppTheme.primaryText)
                        .padding(.horizontal, 14)
                        .frame(height: 44)
                        .background(AppTheme.cardSurface)
                        .clipShape(Capsule())
                        .overlay(
                            Capsule()
                                .stroke(AppTheme.subtleBorder, lineWidth: 1)
                        )
                        .shadow(color: AppTheme.primaryText.opacity(0.05), radius: 6, y: 2)
                    }
                    .buttonStyle(ScalePressButtonStyle())

                    Spacer()

                    Text("我的日记")
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .foregroundStyle(AppTheme.primaryText)

                    Spacer()

                    // Balance spacing on right
                    Color.clear
                        .frame(width: 82, height: 44)
                }
                .padding(.horizontal, 18)
                .padding(.top, 10)
                .padding(.bottom, 14)

                Spacer()

                // Placeholder Content for Saved Diaries
                VStack(spacing: 18) {
                    ZStack {
                        Circle()
                            .fill(AppTheme.accentSoftFill)
                            .frame(width: 96, height: 96)
                        Image(systemName: "book.pages.fill")
                            .font(.system(size: 40))
                            .foregroundStyle(AppTheme.accent)
                    }

                    Text("过往回忆日记")
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .foregroundStyle(AppTheme.primaryText)

                    Text("您和照片聊过的温暖故事，未来都会整理并珍藏在这里。")
                        .font(.system(size: 15))
                        .foregroundStyle(AppTheme.secondaryText)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 44)
                }

                Spacer()
            }
        }
        .interactiveEdgeDismiss {
            withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) {
                appState.showDiaryView = false
            }
        }
    }
}
