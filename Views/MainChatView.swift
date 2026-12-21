import SwiftUI
import PhotosUI

private struct ChatBottomAnchorMaxYKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

private struct FullScreenPhotoPreview {
    let images: [UIImage]
    let initialIndex: Int
    let syncConfirmationIndex: Bool
}

private struct FaceTaggingTarget: Identifiable {
    let id: UUID
    let photoID: UUID
    let image: UIImage
    let tags: [PhotoFaceTag]
    let isPending: Bool
}

struct MainChatView: View {
    @Bindable var appState: AppState
    @Namespace private var photoFlowNamespace

    @State private var selectedPhotoItems: [PhotosPickerItem] = []
    @State private var confirmationPageIndex: Int = 0
    @State private var messageText: String = ""
    @State private var inputFocusTrigger: Int = 0

    // Item 8: Collapsible top photo & metadata header
    @State private var isPhotoHeaderCollapsed: Bool = false

    // Item 7: Scroll-up tracking for floating jump-to-latest downward arrow button
    @State private var chatViewportHeight: CGFloat = 0
    @State private var showScrollToBottomButton: Bool = false

    // Photo preview states (unified zoomable multi-photo preview supports pending, confirmed, and gallery photos)
    @State private var isPhotoGalleryExpanded: Bool = false
    @State private var galleryCardsRevealed: Bool = false
    @State private var fullScreenPreview: FullScreenPhotoPreview? = nil

    // Elderly-friendly Physical Old Photo Scanner, Home Album Discovery & Face Tagging
    @State private var albumDiscovery = AlbumMemoryDiscoveryService()
    @State private var showOldPhotoScanner: Bool = false
    @State private var faceTaggingTarget: FaceTaggingTarget? = nil

    // Toast feedback & keyboard-aware adaptive layout state
    @State private var toastMessage: String? = nil
    @State private var didDismissKeyboardInDrag: Bool = false
    @State private var isKeyboardVisible: Bool = false

    // MARK: - Orange Orb Condensation & Flight Animation State
    @State private var inputBoxFrame: CGRect = .zero
    @State private var isInputMorphing: Bool = false
    @State private var orbVisible: Bool = false
    @State private var orbCenter: CGPoint = .zero
    @State private var orbSize: CGSize = .zero
    @State private var orbCornerRadius: CGFloat = 30
    @State private var orbOpacity: Double = 0
    @State private var orbScale: CGFloat = 1.0
    @State private var isOrbInFlight: Bool = false

    private var tts: TextToSpeechService { TextToSpeechService.shared }
    private var fontSettings: AppFontSettings { AppFontSettings.shared }

    /// Greeting stays centered ONLY when there is no active photo/chat and no outgoing orb in flight.
    /// Flies UP off-screen on chat start, flies back DOWN from off-screen top on "新对话".
    private var isGreetingCentered: Bool {
        !appState.hasActiveConversation && !isOrbInFlight
    }

    var body: some View {
        ZStack {
            // Seamless edge-to-edge warm paper background covering iPhone top status bar & bottom home bar
            AppTheme.background
                .ignoresSafeArea()

            GeometryReader { geo in
                let shouldCompactPhotoHeader = isPhotoHeaderCollapsed || isKeyboardVisible || geo.size.height < 520

                ZStack {
                    // MARK: - Greeting Hero Layer
                    greetingHeroLayer(screenHeight: geo.size.height)
                        .allowsHitTesting(false)
                        .zIndex(2)

                    // MARK: - Main Vertical Layout
                    VStack(spacing: 0) {
                        topBar
                            .fixedSize(horizontal: false, vertical: true)

                        if appState.hasActiveConversation || isOrbInFlight {
                            VStack(spacing: 0) {
                                // Item 8: Expandable / Collapsible Photo + Time/Location Header
                                // Automatically folds into compact 1-row bar while keyboard is open so chat never overflows!
                                if appState.hasConfirmedPhoto {
                                    photoHeaderSection(
                                        screenWidth: geo.size.width,
                                        screenHeight: geo.size.height,
                                        effectivelyCollapsed: shouldCompactPhotoHeader
                                    )
                                    .fixedSize(horizontal: false, vertical: true)
                                    .padding(.top, 2)
                                    .padding(.bottom, 6)
                                }

                                // Item 6 & 7: Scrollable Chat Timeline (strictly clipped & prioritized so layout never breaks)
                                chatMessagesScrollView
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                                    .clipped()
                                    .layoutPriority(1)
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .clipped()
                            .layoutPriority(1)
                            .simultaneousGesture(keyboardDismissSwipeGesture)
                            .transition(.opacity)
                        } else {
                            VStack(spacing: 0) {
                                Spacer(minLength: 0)

                                // Calm Home Inspiration Card (Discovered Old Photo / Era Topics) when keyboard is closed
                                if !isKeyboardVisible && !appState.isLoadingPhoto && appState.pendingPhotoItems.isEmpty {
                                    HomeInspirationCardView(
                                        discovery: albumDiscovery,
                                        chattedAssetIDs: appState.globalMemory.chattedPhotoAssetIDs,
                                        onSelectDiscoveredPhoto: { discovered in
                                            loadDiscoveredAlbumPhoto(discovered)
                                        },
                                        onSelectTopic: { topic in
                                            appState.startEraTopicConversation(
                                                topicTitle: topic.title,
                                                openingQuestion: topic.openingQuestion
                                            )
                                        }
                                    )
                                    .padding(.horizontal, 16)
                                    .padding(.bottom, 14)
                                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                                }
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .contentShape(Rectangle())
                            .layoutPriority(1)
                            .simultaneousGesture(keyboardDismissSwipeGesture)
                        }

                        // Wide Action Slot Directly Above Bottom Input Bar
                        // Hidden while virtual keyboard is up so complex screens (photos + chat + finish buttons) never crush or misalign
                        if !isKeyboardVisible {
                            wideActionBarSlot
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.horizontal, 16)
                                .padding(.bottom, 10)
                                .transition(.opacity.combined(with: .move(edge: .bottom)))
                        }

                        // Bottom Input Bar
                        bottomInputSection(screenSize: geo.size)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 16)
                            .padding(.top, isKeyboardVisible ? 6 : 0)
                            .padding(.bottom, isKeyboardVisible ? 8 : 14)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .zIndex(5)

                    // MARK: - Flying Orange Orb Overlay
                    if orbVisible {
                        RoundedRectangle(cornerRadius: orbCornerRadius, style: .continuous)
                            .fill(AppTheme.accentGradient)
                            .frame(width: orbSize.width, height: orbSize.height)
                            .shadow(color: AppTheme.accent.opacity(0.32), radius: 12, x: 0, y: 4)
                            .scaleEffect(orbScale)
                            .opacity(orbOpacity)
                            .position(orbCenter)
                            .allowsHitTesting(false)
                            .zIndex(25)
                    }

                    // MARK: - Gentle Toast Banner
                    if let toast = toastMessage {
                        VStack {
                            Text(toast)
                                .font(.system(size: 15.5, weight: .semibold))
                                .foregroundStyle(.white)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 18)
                                .padding(.vertical, 11)
                                .background(AppTheme.primaryText.opacity(0.90))
                                .clipShape(Capsule())
                                .shadow(color: .black.opacity(0.14), radius: 10, y: 4)
                                .padding(.horizontal, 24)
                                .padding(.top, 68)
                            Spacer()
                        }
                        .transition(.move(edge: .top).combined(with: .opacity))
                        .zIndex(28)
                        .allowsHitTesting(false)
                    }
                }
                .coordinateSpace(name: "chatStage")
                .onPreferenceChange(InputBoxFramePreferenceKey.self) { rect in
                    if rect.width > 10 && rect.height > 10 {
                        inputBoxFrame = rect
                    }
                }
            }

            // MARK: - Full-Bleed Overlays (Outside GeometryReader so top/bottom safe areas match seamlessly)
            if appState.isLoadingPhoto || !appState.pendingPhotoItems.isEmpty {
                photoConfirmationOverlay
                    .zIndex(30)
            }

            if isPhotoGalleryExpanded {
                verticalPhotoGalleryOverlay
                    .zIndex(34)
                    .transition(.opacity)
            }

            if let preview = fullScreenPreview {
                ZoomableFullScreenPhotoOverlay(
                    images: preview.images,
                    initialIndex: preview.initialIndex,
                    onIndexChanged: { newIndex in
                        if preview.syncConfirmationIndex {
                            confirmationPageIndex = newIndex
                        }
                    },
                    onDismiss: {
                        dismissSinglePreview(animated: true)
                    }
                )
                .zIndex(45)
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }

            if let target = faceTaggingTarget {
                PhotoFaceTaggingOverlay(
                    image: target.image,
                    initialTags: target.tags,
                    knownPeople: appState.globalMemory.sortedPeople,
                    onSave: { updatedTags in
                        if target.isPending {
                            appState.updatePendingPhotoFaceTags(photoID: target.photoID, tags: updatedTags)
                        } else {
                            appState.updateConfirmedPhotoFaceTags(photoID: target.photoID, tags: updatedTags)
                        }
                        let namedCount = updatedTags.filter(\.isNamed).count
                        withAnimation(.spring(response: 0.30, dampingFraction: 0.86)) {
                            faceTaggingTarget = nil
                        }
                        if namedCount > 0 {
                            showToast("已记住这 \(namedCount) 位亲友，聊起来我都会认得他们哦")
                        }
                    },
                    onDismiss: {
                        withAnimation(.spring(response: 0.30, dampingFraction: 0.86)) {
                            faceTaggingTarget = nil
                        }
                    }
                )
                .zIndex(50)
                .transition(.opacity)
            }
        }
        .fullScreenCover(isPresented: $showOldPhotoScanner) {
            OldPhotoScannerView(
                onPhotoConfirmed: { scannedImage, ocrDateClue in
                    showOldPhotoScanner = false
                    handleScannedPhysicalPhoto(image: scannedImage, ocrDateClue: ocrDateClue)
                },
                onDismiss: {
                    showOldPhotoScanner = false
                }
            )
        }
        .onChange(of: selectedPhotoItems) { _, newItems in
            guard !newItems.isEmpty else { return }
            loadSelectedPhotos(from: newItems)
        }
        .onChange(of: appState.currentSessionID) { _, _ in
            isPhotoHeaderCollapsed = false
            showScrollToBottomButton = false
        }
        .onChange(of: isPhotoGalleryExpanded) { _, _ in
            syncPhotoOverlayFlag()
        }
        .onChange(of: fullScreenPreview != nil) { _, _ in
            syncPhotoOverlayFlag()
        }
        .onChange(of: faceTaggingTarget != nil) { _, _ in
            syncPhotoOverlayFlag()
        }
        .onChange(of: showOldPhotoScanner) { _, _ in
            syncPhotoOverlayFlag()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            withAnimation(.spring(response: 0.30, dampingFraction: 0.88)) {
                isKeyboardVisible = true
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            withAnimation(.spring(response: 0.30, dampingFraction: 0.88)) {
                isKeyboardVisible = false
            }
        }
    }

    // MARK: - Greeting Hero

    private func greetingHeroLayer(screenHeight: CGFloat) -> some View {
        VStack(spacing: 20) {
            Image("AppBrandIcon")
                .resizable()
                .scaledToFill()
                .frame(width: 88, height: 88)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .strokeBorder(AppTheme.cardBorder, lineWidth: 1)
                )
                .shadow(color: Color.black.opacity(0.08), radius: 14, x: 0, y: 6)

            Text("你好，\(appState.userProfile.displayName)！\n今天想聊点啥？")
                .font(.system(size: fontSettings.scaled(26), weight: .bold, design: .rounded))
                .foregroundStyle(AppTheme.primaryText)
                .multilineTextAlignment(.center)
                .lineSpacing(6)
                .padding(.horizontal, 26)
        }
        .offset(y: isGreetingCentered ? -(screenHeight * 0.14) : -(screenHeight * 0.68))
        .scaleEffect(isGreetingCentered ? 1.0 : 0.92)
        .opacity(isGreetingCentered ? 1.0 : 0.0)
        .animation(.spring(response: 0.62, dampingFraction: 0.84), value: isGreetingCentered)
    }

    // MARK: - Refined Harmonious Top Bar

    private var topBar: some View {
        HStack(spacing: 10) {
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                dismissKeyboard()
                withAnimation(.interactiveSpring(response: 0.36, dampingFraction: 0.88, blendDuration: 0.08)) {
                    appState.isSidebarOpen = true
                }
            } label: {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.system(size: 21, weight: .semibold))
                    .foregroundStyle(AppTheme.primaryText)
                    .frame(width: 46, height: 46)
                    .background(AppTheme.cardSurface)
                    .clipShape(Circle())
                    .overlay(
                        Circle().strokeBorder(AppTheme.cardBorder, lineWidth: 1)
                    )
                    .shadow(color: Color.black.opacity(0.04), radius: 6, x: 0, y: 2)
            }
            .buttonStyle(ScalePressButtonStyle())
            .accessibilityLabel("打开历史记录侧边栏")

            Spacer()

            // Voice & Tone Settings button (opens warm voice picker, speed, & auto-speak toggle)
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                dismissKeyboard()
                appState.showVoiceSettings = true
            } label: {
                Image(systemName: tts.isAutoSpeakEnabled ? "speaker.wave.2" : "speaker.slash")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(tts.isAutoSpeakEnabled ? AppTheme.accent : AppTheme.secondaryText)
                    .frame(width: 46, height: 46)
                    .background(AppTheme.cardSurface)
                    .clipShape(Circle())
                    .overlay(
                        Circle().strokeBorder(AppTheme.cardBorder, lineWidth: 1)
                    )
                    .shadow(color: Color.black.opacity(0.04), radius: 6, x: 0, y: 2)
            }
            .buttonStyle(ScalePressButtonStyle())
            .accessibilityLabel("语音播报与音色设置")

            // New Chat button
            if appState.hasActiveConversation {
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    dismissKeyboard()
                    appState.startNewConversation()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "square.and.pencil")
                            .font(.system(size: 16, weight: .semibold))
                        Text("新对话")
                            .font(.system(size: 16, weight: .semibold))
                    }
                    .foregroundStyle(AppTheme.primaryText)
                    .padding(.horizontal, 15)
                    .frame(height: 46)
                    .background(AppTheme.cardSurface)
                    .clipShape(Capsule())
                    .overlay(
                        Capsule().strokeBorder(AppTheme.cardBorder, lineWidth: 1)
                    )
                    .shadow(color: Color.black.opacity(0.04), radius: 6, x: 0, y: 2)
                }
                .buttonStyle(ScalePressButtonStyle())
                .transition(.opacity.combined(with: .scale(scale: 0.92)))
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 6)
    }

    // MARK: - Item 8: Expandable / Collapsible Top Photo & Metadata Section

    @ViewBuilder
    private func photoHeaderSection(
        screenWidth: CGFloat,
        screenHeight: CGFloat,
        effectivelyCollapsed: Bool
    ) -> some View {
        if effectivelyCollapsed {
            // Compact 1-row collapsed bar giving maximum reading room for conversation
            HStack(spacing: 10) {
                if let topPhoto = appState.confirmedPhotos.last {
                    Image(uiImage: topPhoto.image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 34, height: 34)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(AppTheme.cardBorder, lineWidth: 0.8)
                        )
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text(appState.confirmedPhotos.count > 1 ? "已选 \(appState.confirmedPhotos.count) 张照片" : "已选照片")
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(AppTheme.primaryText)

                    let metaLine = [appState.sessionMemory.confirmedTime, appState.sessionMemory.confirmedLocation]
                        .filter { !$0.isEmpty }
                        .joined(separator: " · ")
                    if !metaLine.isEmpty {
                        Text(metaLine)
                            .font(.system(size: 12.5))
                            .foregroundStyle(AppTheme.secondaryText)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 6)

                HStack(spacing: 4) {
                    Text("展开照片")
                        .font(.system(size: 14, weight: .semibold))
                    Image(systemName: "chevron.down")
                        .font(.system(size: 12, weight: .semibold))
                }
                .foregroundStyle(AppTheme.accent)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(AppTheme.accentSoftFill)
                .clipShape(Capsule())
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(AppTheme.cardSurface)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(AppTheme.cardBorder, lineWidth: 1)
            )
            .padding(.horizontal, 16)
            .contentShape(Rectangle())
            .onTapGesture {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                dismissKeyboard()
                withAnimation(.spring(response: 0.40, dampingFraction: 0.86)) {
                    isPhotoHeaderCollapsed = false
                }
            }
            .transition(.opacity.combined(with: .move(edge: .top)))
        } else {
            VStack(spacing: 8) {
                stackedPhotosHero(
                    screenWidth: screenWidth,
                    screenHeight: screenHeight,
                    compact: !appState.messages.isEmpty || appState.isAIThinking
                )

                // Metadata chips + Collapse button in one calm, tidy row
                HStack(spacing: 8) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            if !appState.sessionMemory.confirmedTime.isEmpty {
                                Label(appState.sessionMemory.confirmedTime, systemImage: "calendar")
                                    .font(.system(size: 13.5, weight: .medium))
                                    .foregroundStyle(AppTheme.accent)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(AppTheme.accentSoftFill)
                                    .clipShape(Capsule())
                            }
                            if !appState.sessionMemory.confirmedLocation.isEmpty {
                                Label(appState.sessionMemory.confirmedLocation, systemImage: "mappin.and.ellipse")
                                    .font(.system(size: 13.5, weight: .medium))
                                    .foregroundStyle(AppTheme.secondaryText)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(AppTheme.cardSurface)
                                    .clipShape(Capsule())
                                    .overlay(
                                        Capsule().strokeBorder(AppTheme.cardBorder, lineWidth: 0.8)
                                    )
                            }
                            if let taggablePhoto = appState.confirmedPhotos.last(where: { !$0.faceTags.isEmpty }) {
                                let totalFaces = taggablePhoto.faceTags.count
                                let namedFaces = taggablePhoto.faceTags.filter(\.isNamed).count
                                Button {
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    dismissKeyboard()
                                    withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
                                        faceTaggingTarget = FaceTaggingTarget(
                                            id: UUID(),
                                            photoID: taggablePhoto.id,
                                            image: taggablePhoto.image,
                                            tags: taggablePhoto.faceTags,
                                            isPending: false
                                        )
                                    }
                                } label: {
                                    Label(
                                        namedFaces > 0 ? "已认亲 \(namedFaces)/\(totalFaces)" : "点脸认亲(\(totalFaces)人)",
                                        systemImage: "person.crop.rectangle.badge.plus"
                                    )
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .foregroundStyle(AppTheme.accent)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(AppTheme.accentSoftFill)
                                    .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .frame(height: 32)

                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        withAnimation(.spring(response: 0.40, dampingFraction: 0.86)) {
                            isPhotoHeaderCollapsed = true
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text("收起")
                                .font(.system(size: 13.5, weight: .semibold))
                            Image(systemName: "chevron.up")
                                .font(.system(size: 11.5, weight: .semibold))
                        }
                        .foregroundStyle(AppTheme.secondaryText)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(AppTheme.surfaceMuted)
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("收起顶部照片与时间信息")
                }
                .padding(.horizontal, 18)
            }
            .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
        }
    }

    // MARK: - Item 6 & 7: Scrollable Chat Timeline (Starts at Bottom + Jump-to-Latest Button)

    private var chatMessagesScrollView: some View {
        ScrollViewReader { proxy in
            GeometryReader { scrollGeo in
                ZStack(alignment: .bottomTrailing) {
                    ScrollView(.vertical, showsIndicators: false) {
                        LazyVStack(spacing: 14) {
                            ForEach(appState.messages) { message in
                                chatBubbleRow(message)
                                    .id(message.id)
                                    .transition(
                                        message.role == .user
                                        ? .asymmetric(
                                            insertion: .scale(scale: 0.78, anchor: .trailing).combined(with: .opacity),
                                            removal: .opacity
                                        )
                                        : .move(edge: .bottom).combined(with: .opacity)
                                    )
                            }

                            if appState.isAIThinking {
                                aiStatusBubble(text: appState.aiThinkingStatusText, isDiaryProgress: false)
                                    .id("ai_thinking_anchor")
                                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                            }

                            if appState.isGeneratingDiary {
                                aiStatusBubble(text: "正在总结并生成日记...", isDiaryProgress: true)
                                    .id("diary_gen_anchor")
                                    .transition(.opacity.combined(with: .scale(scale: 0.97)))
                            }

                            // Invisible bottom anchor that tracks whether user has scrolled up
                            Color.clear
                                .frame(height: 6)
                                .background(
                                    GeometryReader { anchorGeo in
                                        Color.clear.preference(
                                            key: ChatBottomAnchorMaxYKey.self,
                                            value: anchorGeo.frame(in: .named("chatScroll")).maxY
                                        )
                                    }
                                )
                                .id("chat_bottom_anchor")
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                        .padding(.bottom, 14)
                    }
                    .defaultScrollAnchor(.bottom)
                    .coordinateSpace(name: "chatScroll")
                    .scrollBounceBehavior(.always)
                    .scrollDismissesKeyboard(.interactively)
                    .onPreferenceChange(ChatBottomAnchorMaxYKey.self) { bottomMaxY in
                        let viewportH = scrollGeo.size.height
                        guard viewportH > 0 else { return }
                        let isFarAboveBottom = (bottomMaxY - viewportH) > 85
                        if isFarAboveBottom != showScrollToBottomButton {
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                                showScrollToBottomButton = isFarAboveBottom
                            }
                        }
                    }

                    // Item 7: Floating downward arrow button to jump back to newest messages
                    if showScrollToBottomButton {
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            withAnimation(.easeOut(duration: 0.30)) {
                                proxy.scrollTo("chat_bottom_anchor", anchor: .bottom)
                            }
                        } label: {
                            Image(systemName: "chevron.down")
                                .font(.system(size: 18, weight: .bold))
                                .foregroundStyle(AppTheme.primaryText)
                                .frame(width: 44, height: 44)
                                .background(AppTheme.cardSurface)
                                .clipShape(Circle())
                                .overlay(
                                    Circle().strokeBorder(AppTheme.cardBorder, lineWidth: 1)
                                )
                                .shadow(color: Color.black.opacity(0.10), radius: 10, x: 0, y: 4)
                        }
                        .buttonStyle(ScalePressButtonStyle())
                        .padding(.trailing, 18)
                        .padding(.bottom, 12)
                        .transition(.scale(scale: 0.82).combined(with: .opacity))
                        .accessibilityLabel("回到最新对话")
                    }
                }
                .onAppear {
                    chatViewportHeight = scrollGeo.size.height
                    DispatchQueue.main.async {
                        proxy.scrollTo("chat_bottom_anchor", anchor: .bottom)
                    }
                }
                .onChange(of: appState.currentSessionID) { _, _ in
                    DispatchQueue.main.async {
                        proxy.scrollTo("chat_bottom_anchor", anchor: .bottom)
                    }
                }
                .onChange(of: appState.messages.count) { _, _ in
                    withAnimation(.easeOut(duration: 0.28)) {
                        proxy.scrollTo("chat_bottom_anchor", anchor: .bottom)
                    }
                }
                .onChange(of: appState.isAIThinking) { _, _ in
                    withAnimation(.easeOut(duration: 0.24)) {
                        proxy.scrollTo("chat_bottom_anchor", anchor: .bottom)
                    }
                }
                .onChange(of: appState.isGeneratingDiary) { _, _ in
                    withAnimation(.easeOut(duration: 0.24)) {
                        proxy.scrollTo("chat_bottom_anchor", anchor: .bottom)
                    }
                }
                .onChange(of: isKeyboardVisible) { _, visible in
                    if visible {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                            withAnimation(.easeOut(duration: 0.24)) {
                                proxy.scrollTo("chat_bottom_anchor", anchor: .bottom)
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Calm, Editorial Chat Bubbles (Zero stamped app icons or harsh glows)

    @ViewBuilder
    private func chatBubbleRow(_ message: ChatMessage) -> some View {
        if message.role == .user {
            HStack {
                Spacer(minLength: 52)
                VStack(alignment: .trailing, spacing: 5) {
                    Text(message.text)
                        .font(.system(size: fontSettings.scaled(19), weight: .medium))
                        .foregroundStyle(.white)
                        .lineSpacing(5)

                    if let clip = message.voiceClip, clip.fileExists {
                        HStack(spacing: 4) {
                            Image(systemName: "waveform")
                                .font(.system(size: 10.5, weight: .bold))
                            Text("原声已留存 \(Int(max(1, clip.durationSeconds.rounded())))秒")
                                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                        }
                        .foregroundStyle(Color.white.opacity(0.84))
                    }
                }
                .padding(.horizontal, 17)
                .padding(.vertical, 12)
                .background(AppTheme.accent)
                .clipShape(
                    UnevenRoundedRectangle(
                        topLeadingRadius: 20,
                        bottomLeadingRadius: 20,
                        bottomTrailingRadius: 6,
                        topTrailingRadius: 20,
                        style: .continuous
                    )
                )
                .shadow(color: Color.black.opacity(0.06), radius: 6, x: 0, y: 2)
            }
        } else {
            HStack {
                VStack(alignment: .leading, spacing: 12) {
                    Text(message.text)
                        .font(.system(size: fontSettings.scaled(19.5), weight: .regular))
                        .foregroundStyle(AppTheme.primaryText)
                        .lineSpacing(6)
                        .fixedSize(horizontal: false, vertical: true)

                    // Refined Keepsake Diary Attachment Card when diary is finished
                    if let diaryID = message.linkedDiaryID {
                        Button {
                            guard !appState.shouldSuppressMainChatTap else { return }
                            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                            appState.openDiaryDirectly(id: diaryID)
                        } label: {
                            HStack(spacing: 12) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                                        .fill(AppTheme.accentSoftFill)
                                        .frame(width: 42, height: 42)
                                    Image(systemName: "book.pages.fill")
                                        .font(.system(size: 19, weight: .semibold))
                                        .foregroundStyle(AppTheme.accent)
                                }

                                VStack(alignment: .leading, spacing: 2) {
                                    Text("查看这篇日记")
                                        .font(.system(size: 17.5, weight: .bold, design: .rounded))
                                        .foregroundStyle(AppTheme.primaryText)
                                    Text("点击阅读图文并可随时修改")
                                        .font(.system(size: 13.5))
                                        .foregroundStyle(AppTheme.secondaryText)
                                }

                                Spacer()

                                Image(systemName: "arrow.right")
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundStyle(AppTheme.accent)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 11)
                            .background(AppTheme.background)
                            .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 15, style: .continuous)
                                    .strokeBorder(AppTheme.accent.opacity(0.28), lineWidth: 1)
                            )
                        }
                        .buttonStyle(ScalePressButtonStyle())
                    }

                    if message.isError, let retry = appState.lastFailedAction {
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            retry()
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "arrow.clockwise")
                                    .font(.system(size: 15, weight: .semibold))
                                Text("再试一次")
                                    .font(.system(size: 16, weight: .semibold))
                            }
                            .foregroundStyle(AppTheme.accent)
                            .padding(.horizontal, 15)
                            .frame(height: 40)
                            .background(AppTheme.accentSoftFill)
                            .clipShape(Capsule())
                        }
                        .buttonStyle(ScalePressButtonStyle())
                    }

                    if !message.isError {
                        let speakKey = "msg_\(message.id.uuidString)"
                        let isSpeaking = tts.speakingID == speakKey
                        let isLoadingVoice = tts.loadingID == speakKey
                        HStack {
                            Spacer()
                            Button {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                tts.toggleSpeak(id: speakKey, text: message.text)
                            } label: {
                                HStack(spacing: 4) {
                                    if isLoadingVoice {
                                        ProgressView()
                                            .scaleEffect(0.70)
                                            .tint(AppTheme.accent)
                                    } else {
                                        Image(systemName: isSpeaking ? "stop.circle.fill" : "speaker.wave.2")
                                            .font(.system(size: 13.5, weight: .medium))
                                    }
                                    Text(isLoadingVoice ? "准备中" : (isSpeaking ? "停止" : "朗读"))
                                        .font(.system(size: 13.5, weight: .medium))
                                }
                                .foregroundStyle((isSpeaking || isLoadingVoice) ? AppTheme.accent : AppTheme.secondaryText.opacity(0.85))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.horizontal, 17)
                .padding(.vertical, 14)
                .background(AppTheme.cardSurface)
                .clipShape(
                    UnevenRoundedRectangle(
                        topLeadingRadius: 8,
                        bottomLeadingRadius: 20,
                        bottomTrailingRadius: 20,
                        topTrailingRadius: 20,
                        style: .continuous
                    )
                )
                .overlay(
                    UnevenRoundedRectangle(
                        topLeadingRadius: 8,
                        bottomLeadingRadius: 20,
                        bottomTrailingRadius: 20,
                        topTrailingRadius: 20,
                        style: .continuous
                    )
                    .strokeBorder(AppTheme.cardBorder, lineWidth: 1)
                )
                .shadow(color: Color.black.opacity(0.03), radius: 6, x: 0, y: 2)

                Spacer(minLength: 34)
            }
        }
    }

    private func aiStatusBubble(text: String, isDiaryProgress: Bool) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 10) {
                    ProgressView()
                        .tint(AppTheme.accent)
                    Text(text)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(isDiaryProgress ? AppTheme.accent : AppTheme.primaryText)
                }

                if isDiaryProgress {
                    Text("正在为您整理照片与回忆，请稍候片刻...")
                        .font(.system(size: 14.5))
                        .foregroundStyle(AppTheme.secondaryText)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 13)
            .background(AppTheme.cardSurface)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(isDiaryProgress ? AppTheme.accent.opacity(0.30) : AppTheme.cardBorder, lineWidth: 1)
            )

            Spacer(minLength: 40)
        }
    }

    // MARK: - Wide Action Bar Slot Directly Above Input Box

    @ViewBuilder
    private var wideActionBarSlot: some View {
        if !appState.hasActiveConversation && !isOrbInFlight {
            HStack(spacing: 10) {
                PhotosPicker(
                    selection: $selectedPhotoItems,
                    maxSelectionCount: 9,
                    matching: .images,
                    photoLibrary: .shared()
                ) {
                    HStack(spacing: 8) {
                        Image(systemName: "photo.on.rectangle.angled")
                            .font(.system(size: 19, weight: .semibold))
                            .foregroundStyle(.white)

                        Text("相册选照")
                            .font(.system(size: 18, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 14)
                    .frame(maxWidth: .infinity)
                    .frame(height: 58)
                    .background(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .fill(AppTheme.accentGradient)
                    )
                    .shadow(color: AppTheme.accent.opacity(0.24), radius: 10, x: 0, y: 4)
                }
                .buttonStyle(ScalePressButtonStyle())
                .matchedGeometryEffect(id: "photoPickerButton", in: photoFlowNamespace)

                Button {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    dismissKeyboard()
                    showOldPhotoScanner = true
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "camera.viewfinder")
                            .font(.system(size: 19, weight: .semibold))
                            .foregroundStyle(AppTheme.accent)

                        Text("拍纸质老照")
                            .font(.system(size: 17.5, weight: .bold, design: .rounded))
                            .foregroundStyle(AppTheme.primaryText)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 12)
                    .frame(maxWidth: .infinity)
                    .frame(height: 58)
                    .background(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .fill(AppTheme.cardSurface)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .strokeBorder(AppTheme.accent.opacity(0.36), lineWidth: 1.2)
                    )
                    .shadow(color: Color.black.opacity(0.05), radius: 8, x: 0, y: 3)
                }
                .buttonStyle(ScalePressButtonStyle())
                .accessibilityLabel("用相机翻拍纸质老照片并自动裁边摆正")
            }
        } else if appState.shouldShowFinishChatButton {
            // 50/50 split bar — Left: "差不多就这么多信息" | Right: "补充更多信息"
            HStack(spacing: 10) {
                Button {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    dismissKeyboard()
                    appState.generateDiaryFromCurrentConversation()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "book.closed.fill")
                            .font(.system(size: 16, weight: .semibold))
                        Text("差不多就这么多信息")
                            .font(.system(size: 16, weight: .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(
                        RoundedRectangle(cornerRadius: 17, style: .continuous)
                            .fill(AppTheme.accent)
                    )
                    .shadow(color: Color.black.opacity(0.07), radius: 8, x: 0, y: 3)
                }
                .buttonStyle(ScalePressButtonStyle())

                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    appState.beginAddingMoreDetails()
                    inputFocusTrigger += 1
                    showToast("请继续打字或按住说话，补充更多回忆细节")
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "plus.bubble")
                            .font(.system(size: 16, weight: .semibold))
                        Text("补充更多信息")
                            .font(.system(size: 16, weight: .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                    .foregroundStyle(AppTheme.primaryText)
                    .padding(.horizontal, 10)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(
                        RoundedRectangle(cornerRadius: 17, style: .continuous)
                            .fill(AppTheme.cardSurface)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 17, style: .continuous)
                            .strokeBorder(AppTheme.cardBorder, lineWidth: 1)
                    )
                    .shadow(color: Color.black.opacity(0.04), radius: 6, x: 0, y: 2)
                }
                .buttonStyle(ScalePressButtonStyle())
            }
            .transition(.move(edge: .bottom).combined(with: .opacity))
        } else if appState.isAddingMoreDetails && !appState.isGeneratingDiary && !appState.isAIThinking {
            HStack(spacing: 10) {
                Text("正在补充更多细节，说完即可生成日记")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(AppTheme.secondaryText)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Button {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    dismissKeyboard()
                    appState.generateDiaryFromCurrentConversation()
                } label: {
                    Text("生成日记")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 6)
                        .background(AppTheme.accent)
                        .clipShape(Capsule())
                }
                .buttonStyle(ScalePressButtonStyle())
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(AppTheme.cardSurface)
            .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .strokeBorder(AppTheme.cardBorder, lineWidth: 1)
            )
            .transition(.opacity.combined(with: .move(edge: .bottom)))
        }
    }

    // MARK: - Bottom Input Section

    private func bottomInputSection(screenSize: CGSize) -> some View {
        HStack(alignment: .bottom, spacing: 10) {
            VoiceCapableInputBar(
                text: $messageText,
                placeholderFocused: appState.isAddingMoreDetails ? "说说您想补充的更多细节..." : "说点什么，聊聊这段回忆...",
                placeholderIdle: appState.isAddingMoreDetails ? "按住说话，或点右侧免按畅聊" : "按住说话，或点右侧畅聊",
                isDisabled: appState.isGeneratingDiary,
                showHandsFreeButton: true,
                captureOriginalAudio: true,
                coordinateSpaceName: "chatStage",
                focusTrigger: inputFocusTrigger,
                onSubmit: { submitted, _ in
                    triggerOrbSendAnimation(text: submitted, voiceClip: nil, screenSize: screenSize)
                },
                onVoiceCaptureReady: { capture in
                    appState.presentVoiceReview(
                        transcript: capture.transcript,
                        confirmButtonTitle: "确认发送",
                        capturedAudioURL: capture.tempAudioURL,
                        capturedDuration: capture.duration
                    ) { confirmedText, savedClip in
                        triggerOrbSendAnimation(text: confirmedText, voiceClip: savedClip, screenSize: screenSize)
                    }
                },
                onFocusChanged: { focused in
                    withAnimation(.spring(response: 0.30, dampingFraction: 0.88)) {
                        isKeyboardVisible = focused
                    }
                },
                onRecordingStateChanged: { recording in
                    appState.isVoiceRecordingActive = recording
                },
                onToastMessage: { msg in
                    showToast(msg)
                }
            )
            .opacity(isInputMorphing ? 0.0 : 1.0)
            .scaleEffect(isInputMorphing ? 0.92 : 1.0)

            // Calm, refined circular photo picker beside input bar when active & keyboard is closed
            // (Hidden while keyboard is open so typing has full width and zero overlap with dismiss-keyboard button)
            if (appState.hasActiveConversation || isOrbInFlight) && !isKeyboardVisible {
                PhotosPicker(
                    selection: $selectedPhotoItems,
                    maxSelectionCount: 9,
                    matching: .images,
                    photoLibrary: .shared()
                ) {
                    Image(systemName: "photo.badge.plus")
                        .font(.system(size: 21, weight: .semibold))
                        .foregroundStyle(AppTheme.accent)
                        .frame(width: 56, height: 56)
                        .background(AppTheme.cardSurface)
                        .clipShape(Circle())
                        .overlay(
                            Circle().strokeBorder(AppTheme.cardBorder, lineWidth: 1)
                        )
                        .shadow(color: Color.black.opacity(0.05), radius: 6, x: 0, y: 2)
                }
                .buttonStyle(ScalePressButtonStyle())
                .matchedGeometryEffect(id: "photoPickerButton", in: photoFlowNamespace)
                .accessibilityLabel("添加更多照片")
            }
        }
        .animation(.spring(response: 0.42, dampingFraction: 0.84), value: appState.hasActiveConversation)
        .animation(.spring(response: 0.42, dampingFraction: 0.84), value: appState.shouldShowFinishChatButton)
        .animation(.spring(response: 0.38, dampingFraction: 0.84), value: appState.isAddingMoreDetails)
    }

    // MARK: - Input Condensation -> Orange Orb -> Right-Side Flight

    private func triggerOrbSendAnimation(text: String, voiceClip: ElderVoiceClip? = nil, screenSize: CGSize) {
        let startRect: CGRect = {
            if inputBoxFrame.width > 20 && inputBoxFrame.height > 20 {
                return inputBoxFrame
            }
            return CGRect(
                x: 16,
                y: screenSize.height - 76,
                width: screenSize.width - 32,
                height: 60
            )
        }()

        orbCenter = CGPoint(x: startRect.midX, y: startRect.midY)
        orbSize = CGSize(width: startRect.width, height: startRect.height)
        orbCornerRadius = startRect.height / 2
        orbScale = 1.0
        orbOpacity = 1.0
        orbVisible = true

        withAnimation(.spring(response: 0.60, dampingFraction: 0.84)) {
            isOrbInFlight = true
        }
        withAnimation(.easeOut(duration: 0.10)) {
            isInputMorphing = true
        }

        withAnimation(.spring(response: 0.24, dampingFraction: 0.80)) {
            orbSize = CGSize(width: 34, height: 34)
            orbCornerRadius = 17
        }

        let targetX = screenSize.width - 42
        let targetY: CGFloat = {
            if appState.messages.isEmpty && !appState.hasConfirmedPhoto {
                return max(screenSize.height * 0.24, 150)
            } else if appState.messages.isEmpty && appState.hasConfirmedPhoto {
                return max(screenSize.height * 0.48, 320)
            } else {
                return max(startRect.minY - 88, screenSize.height * 0.56)
            }
        }()

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.20) {
            withAnimation(.spring(response: 0.42, dampingFraction: 0.82)) {
                orbCenter = CGPoint(x: targetX, y: targetY)
                orbScale = 0.88
            }

            withAnimation(.easeOut(duration: 0.24).delay(0.08)) {
                isInputMorphing = false
            }
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.50) {
            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
            appState.commitUserMessage(text, voiceClip: voiceClip)

            withAnimation(.easeOut(duration: 0.16)) {
                orbOpacity = 0.0
                orbScale = 1.18
            }

            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                orbVisible = false
                isOrbInFlight = false
            }
        }
    }

    // MARK: - Stacked Confirmed Photo Hero

    private func stackedPhotosHero(screenWidth: CGFloat, screenHeight: CGFloat, compact: Bool) -> some View {
        let cardWidth = max(screenWidth - 36, 200)
        let cardHeight: CGFloat = compact
            ? min(max(screenHeight * 0.18, 142), 182)
            : min(max(screenHeight * 0.25, 188), 248)
        let visiblePhotos = Array(appState.confirmedPhotos.suffix(4))
        let totalCount = visiblePhotos.count

        return ZStack {
            ForEach(Array(visiblePhotos.enumerated()), id: \.element.id) { index, item in
                let depthFromTop = totalCount - 1 - index
                let scale = max(0.89, 1.0 - CGFloat(depthFromTop) * 0.04)
                let yOffset = CGFloat(depthFromTop) * (compact ? 6 : 9)
                let rotation: Double = {
                    switch depthFromTop {
                    case 0: return 0
                    case 1: return -1.8
                    case 2: return 1.6
                    default: return -1.0
                    }
                }()

                BoundedFillImage(image: item.image, cornerRadius: 18)
                    .frame(width: cardWidth, height: cardHeight)
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(Color.white.opacity(depthFromTop == 0 ? 0.90 : 0.72), lineWidth: 2)
                    )
                    .shadow(
                        color: Color.black.opacity(depthFromTop == 0 ? 0.10 : 0.06),
                        radius: depthFromTop == 0 ? 12 : 6,
                        x: 0,
                        y: depthFromTop == 0 ? 5 : 3
                    )
                    .scaleEffect(scale)
                    .offset(y: yOffset)
                    .rotationEffect(.degrees(rotation))
                    .zIndex(Double(index))
            }

            if appState.confirmedPhotos.count > 1 {
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        HStack(spacing: 5) {
                            Image(systemName: "photo.stack.fill")
                                .font(.system(size: 12.5, weight: .semibold))
                            Text("\(appState.confirmedPhotos.count) 张")
                                .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5)
                        .background(Color.black.opacity(0.56))
                        .clipShape(Capsule())
                        .padding(10)
                    }
                }
                .frame(width: cardWidth, height: cardHeight)
                .zIndex(10)
            }
        }
        .frame(width: cardWidth, height: cardHeight + CGFloat(min(max(totalCount - 1, 0), 3)) * (compact ? 6 : 9))
        .contentShape(Rectangle())
        .animation(.spring(response: 0.44, dampingFraction: 0.84), value: compact)
        .onTapGesture {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            dismissKeyboard()
            if appState.confirmedPhotos.count > 1 {
                galleryCardsRevealed = false
                withAnimation(.easeOut(duration: 0.22)) {
                    isPhotoGalleryExpanded = true
                }
            } else if let single = appState.confirmedPhotos.first {
                withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) {
                    fullScreenPreview = FullScreenPhotoPreview(
                        images: [single.image],
                        initialIndex: 0,
                        syncConfirmationIndex: false
                    )
                }
            }
        }
    }

    // MARK: - Full-Bleed Photo Loading & Multi-Photo Confirmation Overlay

    private var photoConfirmationOverlay: some View {
        // Snapshot immutable value-type array once so SwiftUI removal transitions
        // can NEVER read an empty live `appState.pendingPhotoItems` with a stale count.
        let items = appState.pendingPhotoItems
        let pendingCount = items.count

        return ZStack {
            Color.black.opacity(0.45)
                .background(.ultraThinMaterial)
                .ignoresSafeArea()

            GeometryReader { geo in
                let cardWidth = max(geo.size.width - 40, 250)
                let imageMaxWidth = cardWidth - 36
                let imageMaxHeight = min(geo.size.height * 0.36, 310)

                VStack {
                    Spacer()

                    if appState.isLoadingPhoto {
                        VStack(spacing: 16) {
                            ProgressView()
                                .scaleEffect(1.35)
                                .tint(AppTheme.accent)

                            Text("正在读取照片信息...")
                                .font(.system(size: 18, weight: .semibold, design: .rounded))
                                .foregroundStyle(AppTheme.primaryText)
                        }
                        .frame(width: min(cardWidth, 290), height: 200)
                        .background(AppTheme.cardSurface)
                        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 24, style: .continuous)
                                .strokeBorder(AppTheme.cardBorder, lineWidth: 1)
                        )
                        .shadow(color: .black.opacity(0.14), radius: 22, y: 10)
                        .transition(.scale(scale: 0.92).combined(with: .opacity))
                    } else if !items.isEmpty {
                        let safeIndex = min(max(confirmationPageIndex, 0), items.count - 1)
                        let previewMeta = items[safeIndex].metadata

                        VStack(spacing: 16) {
                            VStack(spacing: 5) {
                                Text(pendingCount == 1 ? "确认聊聊这张照片吗？" : "确认聊聊这 \(pendingCount) 张照片吗？")
                                    .font(.system(size: 21, weight: .bold, design: .rounded))
                                    .foregroundStyle(AppTheme.primaryText)

                                if previewMeta.hasAnyInfo {
                                    Text(previewMeta.conciseDescription)
                                        .font(.system(size: 14, weight: .medium))
                                        .foregroundStyle(AppTheme.accent)
                                        .multilineTextAlignment(.center)
                                        .lineLimit(2)
                                } else {
                                    Text(pendingCount == 1 ? "轻点照片可全屏放大" : "左右滑动切换 · 轻点照片全屏放大")
                                        .font(.system(size: 14.5))
                                        .foregroundStyle(AppTheme.secondaryText)
                                }
                            }

                            if pendingCount == 1, let single = items.first {
                                Image(uiImage: single.image)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(maxWidth: imageMaxWidth, maxHeight: imageMaxHeight)
                                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                    .overlay(alignment: .bottomTrailing) {
                                        Label("放大预览", systemImage: "arrow.up.left.and.arrow.down.right")
                                            .font(.system(size: 12.5, weight: .semibold))
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 5)
                                            .background(Color.black.opacity(0.55))
                                            .clipShape(Capsule())
                                            .padding(8)
                                    }
                                    .contentShape(Rectangle())
                                    .onTapGesture {
                                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                        withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) {
                                            fullScreenPreview = FullScreenPhotoPreview(
                                                images: [single.image],
                                                initialIndex: 0,
                                                syncConfirmationIndex: false
                                            )
                                        }
                                    }
                            } else {
                                VStack(spacing: 8) {
                                    TabView(selection: $confirmationPageIndex) {
                                        ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                                            Image(uiImage: item.image)
                                                .resizable()
                                                .scaledToFit()
                                                .frame(maxWidth: imageMaxWidth, maxHeight: imageMaxHeight - 16)
                                                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                                .contentShape(Rectangle())
                                                .onTapGesture {
                                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                                    let allImages = items.map(\.image)
                                                    withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) {
                                                        fullScreenPreview = FullScreenPhotoPreview(
                                                            images: allImages,
                                                            initialIndex: idx,
                                                            syncConfirmationIndex: true
                                                        )
                                                    }
                                                }
                                                .tag(idx)
                                        }
                                    }
                                    .tabViewStyle(.page(indexDisplayMode: .never))
                                    .frame(width: imageMaxWidth, height: imageMaxHeight)

                                    HStack(spacing: 10) {
                                        Text("\(safeIndex + 1) / \(pendingCount)")
                                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                                            .foregroundStyle(AppTheme.secondaryText)
                                            .padding(.horizontal, 11)
                                            .padding(.vertical, 4)
                                            .background(AppTheme.surfaceMuted)
                                            .clipShape(Capsule())

                                        Text("点图可全屏放大")
                                            .font(.system(size: 13.5, weight: .medium))
                                            .foregroundStyle(AppTheme.accent)
                                    }
                                }
                            }

                            // Optional "点脸认亲" button if Vision detected human faces on the currently previewed photo
                            let currentPendingItem = items[safeIndex]
                            if !currentPendingItem.faceTags.isEmpty {
                                let totalFaces = currentPendingItem.faceTags.count
                                let namedFaces = currentPendingItem.faceTags.filter(\.isNamed).count
                                Button {
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
                                        faceTaggingTarget = FaceTaggingTarget(
                                            id: UUID(),
                                            photoID: currentPendingItem.id,
                                            image: currentPendingItem.image,
                                            tags: currentPendingItem.faceTags,
                                            isPending: true
                                        )
                                    }
                                } label: {
                                    HStack(spacing: 8) {
                                        Image(systemName: "person.crop.rectangle.badge.plus")
                                            .font(.system(size: 16, weight: .semibold))
                                        Text(namedFaces > 0
                                             ? "已认出 \(namedFaces)/\(totalFaces) 位亲友 · 点此继续标注"
                                             : "检测到 \(totalFaces) 位人物 · 点脸认亲（可选）")
                                            .font(.system(size: 15.5, weight: .semibold, design: .rounded))
                                    }
                                    .foregroundStyle(AppTheme.accent)
                                    .padding(.horizontal, 14)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 44)
                                    .background(AppTheme.accentSoftFill)
                                    .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }

                            HStack(spacing: 12) {
                                Button {
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    withAnimation(.spring(response: 0.36, dampingFraction: 0.85)) {
                                        fullScreenPreview = nil
                                        appState.pendingPhotoItems = []
                                        selectedPhotoItems = []
                                        confirmationPageIndex = 0
                                    }
                                } label: {
                                    Text("重新选择")
                                        .font(.system(size: 17.5, weight: .semibold))
                                        .foregroundStyle(AppTheme.primaryText)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 52)
                                        .background(AppTheme.surfaceMuted)
                                        .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                                }
                                .buttonStyle(ScalePressButtonStyle())

                                Button {
                                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                    fullScreenPreview = nil
                                    confirmationPageIndex = 0
                                    isPhotoHeaderCollapsed = false
                                    appState.confirmPendingPhotosAndAnalyze()
                                } label: {
                                    Text(pendingCount == 1 ? "确认照片" : "确认 \(pendingCount) 张")
                                        .font(.system(size: 17.5, weight: .semibold))
                                        .foregroundStyle(.white)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 52)
                                        .background(AppTheme.accent)
                                        .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                                }
                                .buttonStyle(ScalePressButtonStyle())
                            }
                        }
                        .padding(18)
                        .frame(width: cardWidth)
                        .background(AppTheme.cardSurface)
                        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 24, style: .continuous)
                                .strokeBorder(AppTheme.cardBorder, lineWidth: 1)
                        )
                        .shadow(color: .black.opacity(0.16), radius: 26, y: 12)
                        .transition(.scale(scale: 0.92).combined(with: .opacity))
                    }

                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .transition(.opacity)
    }

    // MARK: - Full-Bleed Vertical Expanded Multi-Photo Gallery Overlay

    private var verticalPhotoGalleryOverlay: some View {
        let orderedPhotos = Array(appState.confirmedPhotos.reversed())

        return ZStack {
            Color.black.opacity(0.86)
                .ignoresSafeArea()
                .onTapGesture {
                    dismissPhotoGallery(animated: true)
                }

            GeometryReader { geo in
                let cardWidth = max(geo.size.width - 40, 220)
                let cardHeight = cardWidth * 3.0 / 4.0

                VStack(spacing: 0) {
                    HStack {
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            dismissPhotoGallery(animated: true)
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "chevron.left")
                                    .font(.system(size: 17, weight: .semibold))
                                Text("返回")
                                    .font(.system(size: 17, weight: .semibold))
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 15)
                            .frame(height: 44)
                            .background(Color.white.opacity(0.18))
                            .clipShape(Capsule())
                        }
                        .buttonStyle(ScalePressButtonStyle())

                        Spacer()

                        Text("共 \(appState.confirmedPhotos.count) 张照片")
                            .font(.system(size: 19, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)

                        Spacer()

                        Color.clear.frame(width: 84, height: 44)
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 10)
                    .padding(.bottom, 12)

                    ScrollView(.vertical, showsIndicators: false) {
                        LazyVStack(spacing: 16) {
                            ForEach(Array(orderedPhotos.enumerated()), id: \.element.id) { index, item in
                                BoundedFillImage(image: item.image, cornerRadius: 18)
                                    .frame(width: cardWidth, height: cardHeight)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                                            .strokeBorder(Color.white.opacity(0.22), lineWidth: 1)
                                    )
                                    .shadow(color: Color.black.opacity(0.30), radius: 14, x: 0, y: 6)
                                    .opacity(galleryCardsRevealed ? 1.0 : 0.0)
                                    .scaleEffect(galleryCardsRevealed ? 1.0 : 0.90)
                                    .offset(y: galleryCardsRevealed ? 0 : -28)
                                    .animation(
                                        .spring(response: 0.46, dampingFraction: 0.84)
                                            .delay(Double(min(index, 8)) * 0.055),
                                        value: galleryCardsRevealed
                                    )
                                    .onTapGesture {
                                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                        let allImages = orderedPhotos.map(\.image)
                                        withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) {
                                            fullScreenPreview = FullScreenPhotoPreview(
                                                images: allImages,
                                                initialIndex: index,
                                                syncConfirmationIndex: false
                                            )
                                        }
                                    }
                            }
                        }
                        .padding(.horizontal, 20)
                        .padding(.top, 8)
                        .padding(.bottom, 44)
                        .frame(maxWidth: .infinity)
                    }
                }
            }
        }
        .onAppear {
            DispatchQueue.main.async {
                galleryCardsRevealed = true
            }
        }
        .interactiveEdgeDismiss(isEnabled: fullScreenPreview == nil) {
            dismissPhotoGallery(animated: false)
        }
    }

    // MARK: - Helpers & Actions

    /// Smooth downward swipe anywhere in the middle screen area dismisses the virtual keyboard
    /// without ever accidentally tapping chat cards, photos, or buttons.
    private var keyboardDismissSwipeGesture: some Gesture {
        DragGesture(minimumDistance: 16, coordinateSpace: .local)
            .onChanged { value in
                guard !didDismissKeyboardInDrag else { return }
                if value.translation.height > 26,
                   abs(value.translation.height) > abs(value.translation.width) * 1.25 {
                    didDismissKeyboardInDrag = true
                    dismissKeyboard()
                }
            }
            .onEnded { _ in
                didDismissKeyboardInDrag = false
            }
    }

    private func dismissKeyboard() {
        UIApplication.dismissKeyboard()
    }

    private func showToast(_ text: String) {
        withAnimation(.spring(response: 0.34, dampingFraction: 0.85)) {
            toastMessage = text
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) {
            if toastMessage == text {
                withAnimation(.easeOut(duration: 0.25)) {
                    toastMessage = nil
                }
            }
        }
    }

    private func dismissPhotoGallery(animated: Bool) {
        if animated {
            withAnimation(.spring(response: 0.34, dampingFraction: 0.88)) {
                isPhotoGalleryExpanded = false
                galleryCardsRevealed = false
            }
        } else {
            isPhotoGalleryExpanded = false
            galleryCardsRevealed = false
        }
    }

    private func dismissSinglePreview(animated: Bool) {
        if animated {
            withAnimation(.spring(response: 0.34, dampingFraction: 0.88)) {
                fullScreenPreview = nil
            }
        } else {
            fullScreenPreview = nil
        }
    }

    private func syncPhotoOverlayFlag() {
        appState.isPhotoOverlayPresented = isPhotoGalleryExpanded
            || fullScreenPreview != nil
            || faceTaggingTarget != nil
            || showOldPhotoScanner
    }

    private func handleScannedPhysicalPhoto(image: UIImage, ocrDateClue: String?) {
        dismissKeyboard()
        confirmationPageIndex = 0
        withAnimation(.easeInOut(duration: 0.20)) {
            appState.isLoadingPhoto = true
        }
        Task {
            let faces = await FaceTaggingService.detectFaces(in: image)
            var meta = PhotoMetadata()
            if let ocrDateClue, !ocrDateClue.isEmpty {
                meta.ocrDateClue = ocrDateClue
            }
            let item = PendingPhotoItem(image: image, metadata: meta, faceTags: faces)
            await MainActor.run {
                withAnimation(.spring(response: 0.44, dampingFraction: 0.84)) {
                    appState.isLoadingPhoto = false
                    appState.pendingPhotoItems = [item]
                }
            }
        }
    }

    private func loadDiscoveredAlbumPhoto(_ discovered: DiscoveredAlbumPhoto) {
        dismissKeyboard()
        confirmationPageIndex = 0
        withAnimation(.easeInOut(duration: 0.20)) {
            appState.isLoadingPhoto = true
        }
        Task {
            let pending = await albumDiscovery.loadFullPendingItem(for: discovered)
            await MainActor.run {
                withAnimation(.spring(response: 0.44, dampingFraction: 0.84)) {
                    appState.isLoadingPhoto = false
                    if let pending {
                        appState.pendingPhotoItems = [pending]
                    } else {
                        showToast("读取这张老照片稍微慢了一点，请再点一次哦")
                    }
                }
            }
        }
    }

    private func loadSelectedPhotos(from items: [PhotosPickerItem]) {
        dismissKeyboard()
        confirmationPageIndex = 0
        withAnimation(.easeInOut(duration: 0.20)) {
            appState.isLoadingPhoto = true
        }

        Task {
            let startTime = Date()
            var loadedItems: [PendingPhotoItem] = []

            for item in items {
                if let data = try? await item.loadTransferable(type: Data.self),
                   let uiImage = UIImage(data: data) {
                    var meta = await PhotoMetadataExtractor.extract(
                        from: data,
                        assetIdentifier: item.itemIdentifier
                    )
                    // If photo has no EXIF date, check on-device Vision OCR for vintage date stamps
                    if (meta.captureDateText ?? "").isEmpty {
                        meta.ocrDateClue = OldPhotoEnhancerService.extractVintageDateClue(from: uiImage)
                    }
                    let faces = await FaceTaggingService.detectFaces(in: uiImage)
                    loadedItems.append(PendingPhotoItem(image: uiImage, metadata: meta, faceTags: faces))
                }
            }

            let elapsed = Date().timeIntervalSince(startTime)
            if elapsed < 0.25 {
                try? await Task.sleep(nanoseconds: UInt64((0.25 - elapsed) * 1_000_000_000))
            }

            await MainActor.run {
                withAnimation(.spring(response: 0.44, dampingFraction: 0.84)) {
                    appState.isLoadingPhoto = false
                    appState.pendingPhotoItems = loadedItems
                }
                selectedPhotoItems = []
            }
        }
    }
}

// MARK: - Strictly Bounded Fill Image

private struct BoundedFillImage: View {
    let image: UIImage
    let cornerRadius: CGFloat

    var body: some View {
        Color.clear
            .overlay(
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            )
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}
