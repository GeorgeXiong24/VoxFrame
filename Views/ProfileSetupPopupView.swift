import SwiftUI
import PhotosUI

enum ProfilePopupMode {
    case onboarding
    case editing
}

struct ProfileSetupPopupView: View {
    @Bindable var appState: AppState
    var mode: ProfilePopupMode = .onboarding

    @State private var selectedAvatarItem: PhotosPickerItem? = nil
    @State private var avatarImage: UIImage? = nil
    @State private var nickname: String = ""
    @State private var selectedGender: UserGender = .female
    @State private var showNameWarning: Bool = false
    @State private var cardVisible: Bool = false
    @State private var showLogoutConfirm: Bool = false

    @FocusState private var isNicknameFocused: Bool

    private var titleText: String {
        mode == .onboarding ? L("完善个人信息", "Complete Your Profile") : L("个人信息", "Profile")
    }

    private var subtitleText: String {
        mode == .onboarding
            ? L("方便我以后亲切地称呼您", "So I know what to call you warmly")
            : L("您可以随时修改头像、昵称或性别", "Update your photo, name, or gender anytime")
    }

    private var primaryButtonText: String {
        mode == .onboarding ? L("开启回忆之旅", "Start My Memoirs") : L("保存修改", "Save Changes")
    }

    var body: some View {
        ZStack {
            // Dimmed blurred backdrop
            Color.black.opacity(cardVisible ? 0.36 : 0.0)
                .background(.ultraThinMaterial.opacity(cardVisible ? 0.85 : 0.0))
                .ignoresSafeArea()
                .onTapGesture {
                    if isNicknameFocused {
                        isNicknameFocused = false
                    } else if mode == .editing {
                        dismissPopup()
                    }
                }

            // Pop-up Card
            VStack(spacing: 24) {
                // Header with close button
                HStack {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(titleText)
                            .font(.system(size: 25, weight: .bold, design: .rounded))
                            .foregroundStyle(AppTheme.primaryText)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(subtitleText)
                            .font(.system(size: 16))
                            .foregroundStyle(AppTheme.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Spacer()

                    Button {
                        dismissPopup()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(AppTheme.secondaryText)
                            .frame(width: 38, height: 38)
                            .background(AppTheme.background)
                            .clipShape(Circle())
                    }
                    .accessibilityLabel(L("关闭", "Close"))
                }

                // Avatar Picker
                let avatarPromptText = avatarImage == nil
                    ? L("点击上传个人头像", "Tap to Upload Photo")
                    : L("点击更换头像", "Tap to Change Photo")
                PhotosPicker(selection: $selectedAvatarItem, matching: .images, photoLibrary: .shared()) {
                    VStack(spacing: 10) {
                        ZStack(alignment: .bottomTrailing) {
                            if let avatarImage {
                                Image(uiImage: avatarImage)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 98, height: 98)
                                    .clipShape(Circle())
                                    .overlay(
                                        Circle()
                                            .stroke(AppTheme.accentLight.opacity(0.6), lineWidth: 3)
                                    )
                            } else {
                                Circle()
                                    .fill(AppTheme.accentSoftFill)
                                    .frame(width: 98, height: 98)
                                    .overlay(
                                        Image(systemName: "person.crop.circle.fill")
                                            .font(.system(size: 52))
                                            .foregroundStyle(AppTheme.accent.opacity(0.65))
                                    )
                                    .overlay(
                                        Circle()
                                            .stroke(AppTheme.accent.opacity(0.22), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                                    )
                            }

                            // Camera badge
                            Image(systemName: "camera.fill")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 32, height: 32)
                                .background(AppTheme.accentGradient)
                                .clipShape(Circle())
                                .overlay(
                                    Circle()
                                        .stroke(Color.white, lineWidth: 2.5)
                                )
                                .shadow(color: AppTheme.accent.opacity(0.28), radius: 5, y: 2)
                        }

                        Text(avatarPromptText)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(AppTheme.accent)
                    }
                }
                .onChange(of: selectedAvatarItem) { _, newItem in
                    guard let newItem else { return }
                    Task {
                        if let data = try? await newItem.loadTransferable(type: Data.self),
                           let uiImage = UIImage(data: data) {
                            await MainActor.run {
                                withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                                    avatarImage = uiImage
                                }
                            }
                        }
                    }
                }

                // Nickname Input (Explicit dark text + visible placeholder regardless of system Dark Mode)
                VStack(alignment: .leading, spacing: 10) {
                    Text(L("姓名 / 昵称", "Name / Nickname"))
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(AppTheme.primaryText)

                    TextField(
                        "",
                        text: $nickname,
                        prompt: Text(L("例如：王奶奶、张叔叔、小明", "e.g., Grandma Rose, Uncle Tom"))
                            .foregroundStyle(AppTheme.secondaryText.opacity(0.65))
                    )
                    .focused($isNicknameFocused)
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(AppTheme.primaryText)
                    .tint(AppTheme.accent)
                    .padding(.horizontal, 16)
                    .frame(height: 58)
                    .background(AppTheme.background)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(
                                showNameWarning
                                ? Color.red.opacity(0.65)
                                : (isNicknameFocused ? AppTheme.accent : AppTheme.subtleBorder),
                                lineWidth: isNicknameFocused || showNameWarning ? 1.5 : 1
                            )
                    )
                    .submitLabel(.done)
                    .toolbar {
                        ToolbarItemGroup(placement: .keyboard) {
                            Spacer()
                            Button {
                                isNicknameFocused = false
                                UIApplication.dismissKeyboard()
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "keyboard.chevron.compact.down")
                                        .font(.system(size: 15, weight: .semibold))
                                    Text(L("收起键盘", "Hide"))
                                        .font(.system(size: 15.5, weight: .semibold))
                                }
                                .foregroundStyle(AppTheme.accent)
                            }
                        }
                    }
                    .onChange(of: nickname) { _, newValue in
                        if !newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            showNameWarning = false
                        }
                    }

                    if showNameWarning {
                        Text(L("请先填写您的姓名或昵称哦", "Please enter your name or nickname first"))
                            .font(.system(size: 15))
                            .foregroundStyle(Color.red.opacity(0.85))
                            .fixedSize(horizontal: false, vertical: true)
                            .transition(.opacity)
                    }
                }

                // Gender Selection
                VStack(alignment: .leading, spacing: 10) {
                    Text(L("性别", "Gender"))
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(AppTheme.primaryText)

                    HStack(spacing: 10) {
                        ForEach(UserGender.allCases) { gender in
                            let isSelected = selectedGender == gender
                            Button {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                withAnimation(.spring(response: 0.3, dampingFraction: 0.78)) {
                                    selectedGender = gender
                                }
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: gender.symbolName)
                                        .font(.system(size: 16, weight: .medium))
                                    Text(gender.displayName)
                                        .font(.system(size: 17, weight: isSelected ? .semibold : .medium))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.75)
                                }
                                .foregroundStyle(isSelected ? .white : AppTheme.primaryText)
                                .padding(.horizontal, 6)
                                .frame(maxWidth: .infinity)
                                .frame(height: 52)
                                .background(
                                    Group {
                                        if isSelected {
                                            AppTheme.accentGradient
                                        } else {
                                            AppTheme.background
                                        }
                                    }
                                )
                                .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                                        .stroke(isSelected ? Color.clear : AppTheme.subtleBorder, lineWidth: 1)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                // Submit & Account Actions
                VStack(spacing: 12) {
                    Button {
                        let trimmed = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
                        if trimmed.isEmpty {
                            UINotificationFeedbackGenerator().notificationOccurred(.warning)
                            withAnimation(.easeInOut(duration: 0.2)) {
                                showNameWarning = true
                            }
                            isNicknameFocused = true
                        } else {
                            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                            isNicknameFocused = false
                            if mode == .onboarding {
                                appState.completeProfileSetup(
                                    nickname: trimmed,
                                    gender: selectedGender,
                                    avatar: avatarImage
                                )
                            } else {
                                withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
                                    cardVisible = false
                                }
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                                    appState.updateUserProfile(
                                        nickname: trimmed,
                                        gender: selectedGender,
                                        avatar: avatarImage
                                    )
                                }
                            }
                        }
                    } label: {
                        Text(primaryButtonText)
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 60)
                            .background(AppTheme.accentGradient)
                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .shadow(color: AppTheme.accent.opacity(0.28), radius: 12, y: 6)
                    }
                    .buttonStyle(ScalePressButtonStyle())

                    if mode == .editing {
                        Button {
                            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                            isNicknameFocused = false
                            UIApplication.dismissKeyboard()
                            showLogoutConfirm = true
                        } label: {
                            HStack(spacing: 7) {
                                Image(systemName: "rectangle.portrait.and.arrow.right")
                                    .font(.system(size: 16, weight: .semibold))
                                Text(L("退出登录", "Sign Out"))
                                    .font(.system(size: 17.5, weight: .semibold))
                            }
                            .foregroundStyle(Color(red: 0.80, green: 0.22, blue: 0.20))
                            .frame(maxWidth: .infinity)
                            .frame(height: 50)
                            .background(Color.red.opacity(0.08))
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .strokeBorder(Color.red.opacity(0.18), lineWidth: 1)
                            )
                        }
                        .buttonStyle(ScalePressButtonStyle())
                    }
                }
                .padding(.top, 4)
            }
            .padding(24)
            .background(AppTheme.cardSurface)
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .shadow(color: Color.black.opacity(0.16), radius: 32, x: 0, y: 16)
            .padding(.horizontal, 22)
            .scaleEffect(cardVisible ? 1.0 : 0.86)
            .opacity(cardVisible ? 1.0 : 0.0)
            .offset(y: cardVisible ? 0 : 28)
            .simultaneousGesture(
                DragGesture(minimumDistance: 20)
                    .onChanged { value in
                        if isNicknameFocused,
                           value.translation.height > 28,
                           abs(value.translation.height) > abs(value.translation.width) * 1.2 {
                            isNicknameFocused = false
                            UIApplication.dismissKeyboard()
                        }
                    }
            )
        }
        .onAppear {
            UIApplication.dismissKeyboard()
            if mode == .editing {
                nickname = appState.userProfile.nickname
                selectedGender = appState.userProfile.gender
                avatarImage = appState.userProfile.avatarImage
            }
            withAnimation(.spring(response: 0.46, dampingFraction: 0.80)) {
                cardVisible = true
            }
        }
        .alert(L("确认退出登录", "Sign Out?"), isPresented: $showLogoutConfirm) {
            Button(L("取消", "Cancel"), role: .cancel) {}
            Button(L("退出登录", "Sign Out"), role: .destructive) {
                isNicknameFocused = false
                withAnimation(.spring(response: 0.30, dampingFraction: 0.86)) {
                    cardVisible = false
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
                    appState.logout()
                }
            }
        } message: {
            Text(L(
                "退出后将返回登录页面，您的回忆日记和历史对话仍会安全保存在本机，随时可以重新进入查看。",
                "You will return to the sign-in screen. Your saved diaries and chat history remain safely stored on this device."
            ))
        }
    }

    private func dismissPopup() {
        isNicknameFocused = false
        withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
            cardVisible = false
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) {
            if mode == .onboarding {
                appState.showProfileSetup = false
            } else {
                appState.showProfileEditor = false
            }
        }
    }
}
