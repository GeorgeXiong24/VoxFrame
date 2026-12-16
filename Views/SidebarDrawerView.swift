import SwiftUI

struct SidebarDrawerView: View {
    @Bindable var appState: AppState
    let drawerOffset: CGFloat
    let progress: CGFloat

    @State private var pendingDeleteItem: ChatHistoryItem? = nil
    @State private var sharedFileItem: ShareableFileItem? = nil
    @State private var exportErrorMessage: String? = nil

    var body: some View {
        GeometryReader { geo in
            let drawerWidth = geo.size.width * 0.82

            ZStack(alignment: .leading) {
                // Smooth proportional dimmed backdrop extending seamlessly edge-to-edge
                if progress > 0.001 {
                    Color.black
                        .opacity(0.28 * progress)
                        .ignoresSafeArea()
                        .onTapGesture {
                            closeSidebar()
                        }
                }

                // Drawer Panel
                ZStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 0) {
                        diaryButton
                            .padding(.horizontal, 16)
                            .padding(.top, 14)
                            .padding(.bottom, 10)

                        voiceSettingsButton
                            .padding(.horizontal, 16)
                            .padding(.bottom, 20)

                        HStack {
                            Text("历史对话")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(AppTheme.secondaryText)

                            Spacer()

                            Button {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                UIApplication.dismissKeyboard()
                                appState.startNewConversation()
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: "plus")
                                        .font(.system(size: 13.5, weight: .semibold))
                                    Text("新对话")
                                        .font(.system(size: 15.5, weight: .semibold))
                                }
                                .foregroundStyle(AppTheme.accent)
                                .padding(.horizontal, 13)
                                .padding(.vertical, 7)
                                .background(AppTheme.accentSoftFill)
                                .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 18)
                        .padding(.bottom, 12)

                        if appState.historyItems.isEmpty {
                            VStack(spacing: 10) {
                                Spacer()
                                Image(systemName: "clock.arrow.circlepath")
                                    .font(.system(size: 32, weight: .light))
                                    .foregroundStyle(AppTheme.secondaryText.opacity(0.42))
                                Text("暂无历史对话")
                                    .font(.system(size: 17))
                                    .foregroundStyle(AppTheme.secondaryText.opacity(0.75))
                                Spacer()
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.bottom, 124)
                        } else {
                            // Use VStack (not LazyVStack) so UIKit contextMenu preview dismissal never stutters or jumps
                            ScrollView(.vertical, showsIndicators: false) {
                                VStack(spacing: 10) {
                                    ForEach(appState.historyItems) { item in
                                        historyRow(item)
                                    }
                                }
                                .padding(.horizontal, 16)
                                .padding(.top, 2)
                                .padding(.bottom, 128)
                            }
                        }
                    }

                    bottomUserProfileOverlay
                }
                .frame(width: drawerWidth)
                .frame(maxHeight: .infinity)
                .background(AppTheme.sidebarBackground.ignoresSafeArea())
                .shadow(color: Color.black.opacity(0.16 * progress), radius: 24, x: 6, y: 0)
                .offset(x: drawerOffset)

                // Summarizing & Exporting .docx Overlay
                if appState.isExportingSessionDocx {
                    ZStack {
                        Color.black.opacity(0.36)
                            .ignoresSafeArea()
                        VStack(spacing: 14) {
                            ProgressView()
                                .scaleEffect(1.25)
                                .tint(AppTheme.accent)
                            Text(appState.exportStatusText)
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(AppTheme.primaryText)
                                .multilineTextAlignment(.center)
                        }
                        .padding(.horizontal, 26)
                        .padding(.vertical, 22)
                        .background(AppTheme.cardSurface)
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .stroke(AppTheme.cardBorder, lineWidth: 1)
                        )
                        .shadow(color: .black.opacity(0.14), radius: 20, y: 8)
                        .padding(.horizontal, 36)
                    }
                    .transition(.opacity)
                    .zIndex(90)
                }
            }
            .allowsHitTesting(progress > 0.01)
        }
        .sheet(item: $sharedFileItem) { item in
            ShareSheetView(items: [item.url])
        }
        .alert("删除历史对话", isPresented: Binding(
            get: { pendingDeleteItem != nil },
            set: { if !$0 { pendingDeleteItem = nil } }
        )) {
            Button("取消", role: .cancel) {
                pendingDeleteItem = nil
            }
            Button("删除", role: .destructive) {
                if let item = pendingDeleteItem {
                    appState.deleteSession(id: item.id)
                }
                pendingDeleteItem = nil
            }
        } message: {
            Text("确定要删除「\(pendingDeleteItem?.title ?? "")」这条历史对话吗？删除后无法恢复。")
        }
        .alert("导出提示", isPresented: Binding(
            get: { exportErrorMessage != nil },
            set: { if !$0 { exportErrorMessage = nil } }
        )) {
            Button("好的", role: .cancel) { exportErrorMessage = nil }
        } message: {
            Text(exportErrorMessage ?? "")
        }
    }

    // MARK: - Top "日记" Button (Restrained Warm Editorial Card)

    private var diaryButton: some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            UIApplication.dismissKeyboard()
            appState.openDiaryList()
        } label: {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(AppTheme.accentSoftFill)
                        .frame(width: 46, height: 46)
                    Image(systemName: "book.closed.fill")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(AppTheme.accent)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("我的日记")
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .foregroundStyle(AppTheme.primaryText)
                    Text(appState.diaries.isEmpty ? "珍藏整理好的回忆" : "共 \(appState.diaries.count) 篇回忆日记")
                        .font(.system(size: 13.5))
                        .foregroundStyle(AppTheme.secondaryText)
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(AppTheme.secondaryText.opacity(0.65))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 13)
            .background(AppTheme.cardSurface)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(AppTheme.cardBorder, lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.03), radius: 6, x: 0, y: 2)
        }
        .buttonStyle(ScalePressButtonStyle())
    }

    private var voiceSettingsButton: some View {
        let tts = TextToSpeechService.shared
        return Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            UIApplication.dismissKeyboard()
            appState.showVoiceSettings = true
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(AppTheme.accentSoftFill)
                        .frame(width: 40, height: 40)
                    Image(systemName: tts.isAutoSpeakEnabled ? "waveform.circle.fill" : "speaker.slash.fill")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(AppTheme.accent)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("语音播报与音色")
                        .font(.system(size: 17.5, weight: .bold, design: .rounded))
                        .foregroundStyle(AppTheme.primaryText)
                    Text(tts.isAutoSpeakEnabled ? "当前：\(tts.currentActiveVoiceDisplayName)" : "已关闭自动播报 · 点击调整")
                        .font(.system(size: 13))
                        .foregroundStyle(AppTheme.secondaryText)
                        .lineLimit(1)
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(AppTheme.secondaryText.opacity(0.65))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .background(AppTheme.cardSurface)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(AppTheme.cardBorder, lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.025), radius: 5, x: 0, y: 2)
        }
        .buttonStyle(ScalePressButtonStyle())
    }

    // MARK: - Bordered History Row (Preserves Crisp Card Border During Context Menu Lift & Smooth Dismiss)

    private func historyRow(_ item: ChatHistoryItem) -> some View {
        let isSelected = appState.selectedHistoryID == item.id
        let cardShape = RoundedRectangle(cornerRadius: 15, style: .continuous)

        return HStack(spacing: 12) {
            Text(item.title)
                .font(.system(size: 18, weight: isSelected ? .semibold : .medium))
                .foregroundStyle(AppTheme.primaryText)
                .lineLimit(1)

            Spacer(minLength: 8)

            Text(item.dateText)
                .font(.system(size: 14.5, weight: .medium, design: .rounded))
                .foregroundStyle(isSelected ? AppTheme.accent : AppTheme.secondaryText)
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            cardShape
                .fill(isSelected ? Color(red: 0.99, green: 0.945, blue: 0.912) : AppTheme.cardSurface)
        )
        .overlay(
            cardShape
                .strokeBorder(
                    isSelected ? AppTheme.accent.opacity(0.38) : AppTheme.cardBorder,
                    lineWidth: isSelected ? 1.2 : 1
                )
        )
        .clipShape(cardShape)
        .contentShape(cardShape)
        .contentShape(.contextMenuPreview, cardShape)
        .onTapGesture {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            UIApplication.dismissKeyboard()
            appState.loadSession(id: item.id)
        }
        .contextMenu {
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                Task {
                    do {
                        let url = try await appState.exportSessionAsDocx(sessionID: item.id)
                        await MainActor.run {
                            sharedFileItem = ShareableFileItem(url: url)
                        }
                    } catch {
                        await MainActor.run {
                            exportErrorMessage = (error as? LocalizedError)?.errorDescription
                                ?? "整理聊天记录时网络稍微慢了一点，请再试一次哦。"
                        }
                    }
                }
            } label: {
                Label("转发（整理为 Word 导出）", systemImage: "square.and.arrow.up")
            }

            Button(role: .destructive) {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                pendingDeleteItem = item
            } label: {
                Label("删除这条记录", systemImage: "trash")
            }
        }
    }

    // MARK: - Bottom User Profile

    private var bottomUserProfileOverlay: some View {
        ZStack(alignment: .bottom) {
            LinearGradient(
                stops: [
                    .init(color: AppTheme.sidebarBackground.opacity(0.0), location: 0.0),
                    .init(color: AppTheme.sidebarBackground.opacity(0.82), location: 0.40),
                    .init(color: AppTheme.sidebarBackground, location: 1.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 140)
            .allowsHitTesting(false)

            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                UIApplication.dismissKeyboard()
                withAnimation(.spring(response: 0.44, dampingFraction: 0.84)) {
                    appState.showProfileEditor = true
                }
            } label: {
                HStack(spacing: 13) {
                    userAvatarView

                    VStack(alignment: .leading, spacing: 2) {
                        Text(appState.userProfile.displayName)
                            .font(.system(size: 19, weight: .bold, design: .rounded))
                            .foregroundStyle(AppTheme.primaryText)
                            .lineLimit(1)

                        Text("\(appState.userProfile.gender.rawValue) · 编辑资料")
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(AppTheme.secondaryText)
                    }

                    Spacer()

                    Image(systemName: "chevron.right")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(AppTheme.secondaryText.opacity(0.65))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(AppTheme.cardSurface)
                        .overlay(
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .strokeBorder(AppTheme.cardBorder, lineWidth: 1)
                        )
                        .shadow(color: Color.black.opacity(0.04), radius: 8, x: 0, y: 2)
                )
            }
            .buttonStyle(ScalePressButtonStyle())
            .padding(.horizontal, 16)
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
                .overlay(Circle().stroke(AppTheme.cardBorder, lineWidth: 1))
        } else {
            ZStack {
                Circle()
                    .fill(AppTheme.accentSoftFill)
                    .frame(width: 48, height: 48)
                Text(String(appState.userProfile.displayName.prefix(1)))
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.accent)
            }
            .overlay(Circle().stroke(AppTheme.accent.opacity(0.20), lineWidth: 1))
        }
    }

    private func closeSidebar() {
        withAnimation(.interactiveSpring(response: 0.34, dampingFraction: 0.88, blendDuration: 0.08)) {
            appState.isSidebarOpen = false
        }
    }
}
