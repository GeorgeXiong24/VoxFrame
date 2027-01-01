import SwiftUI

struct ContentView: View {
    @State private var appState = AppState()
    @State private var sidebarDragOffset: CGFloat = 0
    @State private var isDraggingSidebar: Bool = false

    private var languageSettings: AppLanguageSettings { AppLanguageSettings.shared }

    var body: some View {
        ZStack {
            // Root full-bleed warm alabaster background covering top status bar & bottom home indicator seamlessly
            AppTheme.background
                .ignoresSafeArea()

            GeometryReader { geo in
                let drawerWidth = geo.size.width * 0.82
                let baseOffset: CGFloat = appState.isSidebarOpen ? 0 : -drawerWidth
                let currentDrawerOffset = min(0, max(-drawerWidth, baseOffset + sidebarDragOffset))
                let sidebarProgress = max(0, min(1, 1 + (currentDrawerOffset / drawerWidth)))

                ZStack {
                    if appState.isLoggedIn {
                        // Main Chat with subtle Apple-style parallax shift in sync with sidebar
                        MainChatView(appState: appState)
                            .offset(x: sidebarProgress * 26)
                            .allowsHitTesting(!isDraggingSidebar && !appState.isSidebarOpen)
                            .transition(.opacity)

                        // Silky interactive sidebar drawer (ignores keyboard so drawer never jumps on keyboard toggle)
                        SidebarDrawerView(
                            appState: appState,
                            drawerOffset: currentDrawerOffset,
                            progress: sidebarProgress
                        )
                        .ignoresSafeArea(.keyboard)
                        .zIndex(40)

                        if appState.showDiaryView {
                            DiaryView(appState: appState)
                                .transition(.move(edge: .trailing))
                                .zIndex(50)
                        }

                        if appState.showProfileEditor {
                            ProfileSetupPopupView(appState: appState, mode: .editing)
                                .zIndex(60)
                        }

                        if let reviewSession = appState.activeVoiceReview {
                            VoiceTranscriptReviewOverlay(
                                session: reviewSession,
                                userName: appState.userProfile.displayName,
                                onDismiss: {
                                    appState.dismissVoiceReview()
                                }
                            )
                            .id(reviewSession.id)
                            .transition(.opacity)
                            .zIndex(70)
                        }
                    } else {
                        LoginView(appState: appState)
                            .transition(.opacity)
                    }
                }
                .simultaneousGesture(
                    DragGesture(minimumDistance: 14, coordinateSpace: .local)
                        .onChanged { value in
                            guard appState.isLoggedIn,
                                  !appState.showDiaryView,
                                  !appState.showProfileEditor,
                                  !appState.showVoiceSettings,
                                  appState.activeVoiceReview == nil,
                                  !appState.isVoiceRecordingActive,
                                  !appState.isLoadingPhoto,
                                  !appState.isPhotoOverlayPresented,
                                  appState.pendingPhotos.isEmpty else { return }

                            if !isDraggingSidebar {
                                let isHorizontal = abs(value.translation.width) > abs(value.translation.height) * 1.25
                                guard isHorizontal else { return }

                                if appState.isSidebarOpen && value.translation.width < -12 {
                                    isDraggingSidebar = true
                                    appState.isSidebarSwipeInProgress = true
                                } else if !appState.isSidebarOpen && value.translation.width > 12 {
                                    // Allow swiping left-to-right from ANYWHERE on the main screen to open the left sidebar
                                    isDraggingSidebar = true
                                    appState.isSidebarSwipeInProgress = true
                                    UIApplication.dismissKeyboard()
                                } else {
                                    return
                                }
                            }

                            if appState.isSidebarOpen {
                                sidebarDragOffset = min(0, max(-drawerWidth, value.translation.width))
                            } else {
                                sidebarDragOffset = max(0, min(drawerWidth, value.translation.width))
                            }
                        }
                        .onEnded { value in
                            guard isDraggingSidebar else { return }
                            isDraggingSidebar = false
                            appState.isSidebarSwipeInProgress = false
                            appState.lastSidebarSwipeEndTime = Date()

                            let velocityWidth = value.predictedEndTranslation.width
                            if appState.isSidebarOpen {
                                let shouldClose = value.translation.width < -drawerWidth * 0.28
                                    || velocityWidth < -drawerWidth * 0.42
                                withAnimation(.interactiveSpring(response: 0.34, dampingFraction: 0.88, blendDuration: 0.08)) {
                                    if shouldClose {
                                        appState.isSidebarOpen = false
                                    }
                                    sidebarDragOffset = 0
                                }
                            } else {
                                let shouldOpen = value.translation.width > drawerWidth * 0.24
                                    || velocityWidth > drawerWidth * 0.40
                                if shouldOpen {
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    UIApplication.dismissKeyboard()
                                }
                                withAnimation(.interactiveSpring(response: 0.36, dampingFraction: 0.88, blendDuration: 0.08)) {
                                    if shouldOpen {
                                        appState.isSidebarOpen = true
                                    }
                                    sidebarDragOffset = 0
                                }
                            }
                        }
                )
                .animation(.spring(response: 0.45, dampingFraction: 0.86), value: appState.isLoggedIn)
            }
        }
        .sheet(isPresented: $appState.showVoiceSettings) {
            VoiceSettingsSheetView(
                userName: appState.userProfile.displayName,
                onLogout: {
                    appState.logout()
                }
            )
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
        .onChange(of: appState.isLoggedIn) { _, isLoggedIn in
            if !isLoggedIn {
                sidebarDragOffset = 0
                isDraggingSidebar = false
            }
        }
        .onChange(of: appState.isSidebarOpen) { _, isOpen in
            if isOpen {
                UIApplication.dismissKeyboard()
            }
        }
        .onChange(of: appState.showDiaryView) { _, _ in
            UIApplication.dismissKeyboard()
        }
        .onChange(of: appState.showProfileEditor) { _, _ in
            UIApplication.dismissKeyboard()
        }
        .onChange(of: appState.showVoiceSettings) { _, isPresented in
            if isPresented {
                UIApplication.dismissKeyboard()
            }
        }
        .environment(\.locale, languageSettings.language.locale)
    }
}

#Preview {
    ContentView()
}
