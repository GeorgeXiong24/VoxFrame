import SwiftUI

struct LoginView: View {
    @Bindable var appState: AppState
    @State private var showAppleNotice = false
    @State private var appearAnimation = false

    var body: some View {
        ZStack {
            // Soft warm ambient background
            LinearGradient(
                colors: [
                    AppTheme.background,
                    Color(red: 0.99, green: 0.955, blue: 0.915)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            // Subtle decorative warm glow behind app icon
            Circle()
                .fill(AppTheme.accentLight.opacity(0.16))
                .frame(width: 280, height: 280)
                .blur(radius: 65)
                .offset(y: -140)
                .allowsHitTesting(false)

            VStack(spacing: 0) {
                Spacer()

                // Brand Identity
                VStack(spacing: 20) {
                    Image("AppBrandIcon")
                        .resizable()
                        .scaledToFill()
                        .frame(width: 124, height: 124)
                        .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
                        .shadow(color: AppTheme.primaryText.opacity(0.16), radius: 22, x: 0, y: 12)
                        .scaleEffect(appearAnimation ? 1.0 : 0.88)
                        .opacity(appearAnimation ? 1.0 : 0.0)

                    VStack(spacing: 12) {
                        Text("VoxFrame")
                            .font(.system(size: 34, weight: .bold, design: .rounded))
                            .foregroundStyle(AppTheme.primaryText)

                        Text(L("选一张珍藏的照片，慢慢聊起温暖往事", "Pick a cherished photo and share the stories behind it"))
                            .font(.system(size: 19, weight: .regular))
                            .foregroundStyle(AppTheme.secondaryText)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 20)
                    }
                    .opacity(appearAnimation ? 1.0 : 0.0)
                    .offset(y: appearAnimation ? 0 : 12)
                }

                Spacer()

                // Login Actions
                VStack(spacing: 22) {
                    // Guest Mode Button (Primary Path)
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        withAnimation(.spring(response: 0.48, dampingFraction: 0.82)) {
                            appState.showProfileSetup = true
                        }
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "person.fill")
                                .font(.system(size: 21, weight: .semibold))
                            Text(L("游客模式进入", "Continue as Guest"))
                                .font(.system(size: 21, weight: .semibold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.82)
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .frame(maxWidth: .infinity)
                        .frame(height: 64)
                        .background(AppTheme.accentGradient)
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .shadow(color: AppTheme.accent.opacity(0.32), radius: 14, x: 0, y: 8)
                    }
                    .buttonStyle(ScalePressButtonStyle())

                    // Divider
                    HStack(spacing: 12) {
                        Rectangle()
                            .fill(AppTheme.subtleBorder)
                            .frame(height: 1)
                        Text(L("其他登录方式", "Or sign in with"))
                            .font(.system(size: 15))
                            .foregroundStyle(AppTheme.secondaryText.opacity(0.85))
                            .fixedSize(horizontal: true, vertical: false)
                        Rectangle()
                            .fill(AppTheme.subtleBorder)
                            .frame(height: 1)
                    }
                    .padding(.horizontal, 12)

                    // Apple Sign-In Icon (Placeholder only, no auth flow)
                    VStack(spacing: 8) {
                        Button {
                            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                                showAppleNotice = true
                            }
                            DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
                                withAnimation(.easeOut(duration: 0.25)) {
                                    showAppleNotice = false
                                }
                            }
                        } label: {
                            Image(systemName: "apple.logo")
                                .font(.system(size: 28, weight: .medium))
                                .foregroundStyle(.white)
                                .frame(width: 64, height: 64)
                                .background(Color.black)
                                .clipShape(Circle())
                                .shadow(color: Color.black.opacity(0.18), radius: 10, x: 0, y: 5)
                        }
                        .buttonStyle(ScalePressButtonStyle())
                        .accessibilityLabel(L("使用 Apple 账号登录", "Sign in with Apple"))

                        Text(L("Apple 账号", "Apple ID"))
                            .font(.system(size: 15))
                            .foregroundStyle(AppTheme.secondaryText)
                    }
                }
                .padding(.horizontal, 28)
                .padding(.bottom, 44)
                .opacity(appearAnimation ? 1.0 : 0.0)
                .offset(y: appearAnimation ? 0 : 18)
            }

            // Gentle toast if Apple icon is tapped
            if showAppleNotice {
                VStack {
                    Text(L("Apple 登录暂未开放，请先使用游客模式", "Apple Sign-In isn't available yet. Please continue as Guest."))
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 11)
                        .background(AppTheme.primaryText.opacity(0.88))
                        .clipShape(Capsule())
                        .shadow(color: .black.opacity(0.15), radius: 10, y: 4)
                        .padding(.horizontal, 20)
                        .padding(.top, 16)
                    Spacer()
                }
                .transition(.move(edge: .top).combined(with: .opacity))
                .zIndex(10)
            }

            // Smooth Pop-up Profile Setup Modal
            if appState.showProfileSetup {
                ProfileSetupPopupView(appState: appState)
                    .zIndex(20)
            }
        }
        .onAppear {
            withAnimation(.spring(response: 0.65, dampingFraction: 0.84)) {
                appearAnimation = true
            }
        }
    }
}

struct ScalePressButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.965 : 1.0)
            .opacity(configuration.isPressed ? 0.92 : 1.0)
            .animation(.spring(response: 0.25, dampingFraction: 0.78), value: configuration.isPressed)
    }
}
