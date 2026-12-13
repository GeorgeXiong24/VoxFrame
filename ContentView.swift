import SwiftUI

struct ContentView: View {
    @State private var appState = AppState()
    @State private var sidebarDragOffset: CGFloat = 0

    var body: some View {
        GeometryReader { geo in
            let drawerWidth = geo.size.width * 0.82

            ZStack {
                if appState.isLoggedIn {
                    MainChatView(appState: appState)
                        .transition(.opacity)

                    // Persistent interactive sidebar supporting both left-edge swipe to open and left swipe to close
                    SidebarDrawerView(appState: appState, interactiveOffset: sidebarDragOffset)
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
                } else {
                    LoginView(appState: appState)
                        .transition(.opacity)
                }
            }
            .simultaneousGesture(
                DragGesture(minimumDistance: 14)
                    .onChanged { value in
                        guard appState.isLoggedIn,
                              !appState.showDiaryView,
                              !appState.showProfileEditor,
                              !appState.isLoadingPhoto,
                              appState.pendingPhoto == nil else { return }

                        // Only react to predominantly horizontal swipes
                        guard abs(value.translation.width) > abs(value.translation.height) * 1.15 else { return }

                        if appState.isSidebarOpen {
                            // Swipe left anywhere to close
                            if value.translation.width < 0 {
                                sidebarDragOffset = value.translation.width
                            }
                        } else {
                            // Swipe right starting near the left edge of the screen to open
                            if value.startLocation.x <= 36 && value.translation.width > 0 {
                                sidebarDragOffset = value.translation.width
                            }
                        }
                    }
                    .onEnded { value in
                        guard sidebarDragOffset != 0 else { return }

                        if appState.isSidebarOpen {
                            let shouldClose = value.translation.width < -drawerWidth * 0.25
                                || value.predictedEndTranslation.width < -drawerWidth * 0.45
                            withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) {
                                if shouldClose {
                                    appState.isSidebarOpen = false
                                }
                                sidebarDragOffset = 0
                            }
                        } else {
                            let shouldOpen = value.translation.width > drawerWidth * 0.25
                                || value.predictedEndTranslation.width > drawerWidth * 0.45
                            withAnimation(.spring(response: 0.40, dampingFraction: 0.86)) {
                                if shouldOpen {
                                    appState.isSidebarOpen = true
                                }
                                sidebarDragOffset = 0
                            }
                        }
                    }
            )
            .animation(.spring(response: 0.45, dampingFraction: 0.86), value: appState.isLoggedIn)
            .animation(.spring(response: 0.42, dampingFraction: 0.86), value: appState.isSidebarOpen)
            .animation(.spring(response: 0.40, dampingFraction: 0.86), value: appState.showDiaryView)
        }
    }
}

#Preview {
    ContentView()
}
