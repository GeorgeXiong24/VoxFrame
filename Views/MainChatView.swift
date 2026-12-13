import SwiftUI
import PhotosUI

struct MainChatView: View {
    @Bindable var appState: AppState
    @Namespace private var photoFlowNamespace

    @State private var selectedPhotoItem: PhotosPickerItem? = nil
    @State private var messageText: String = ""
    @State private var isVoiceRecording: Bool = false
    @State private var isVoiceCancelling: Bool = false

    // Photo preview states
    @State private var isPhotoGalleryExpanded: Bool = false
    @State private var zoomedPhotoItem: PhotoCardItem? = nil

    @FocusState private var isInputFocused: Bool

    var body: some View {
        GeometryReader { geo in
            ZStack {
                // Warm serene background
                AppTheme.background
                    .ignoresSafeArea()
                    .onTapGesture {
                        if isInputFocused {
                            isInputFocused = false
                        }
                    }

                VStack(spacing: 0) {
                    // MARK: - Top Navigation Bar
                    topBar

                    // MARK: - Main Content Area
                    if appState.hasConfirmedPhoto {
                        // State B: Confirmed photo(s) stacked cleanly at top 1/4 ~ 1/3 of screen
                        VStack(spacing: 16) {
                            stackedPhotosHero(screenWidth: geo.size.width, screenHeight: geo.size.height)
                                .padding(.top, 10)

                            Spacer()
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            if isInputFocused {
                                isInputFocused = false
                            }
                        }
                    } else {
                        // State A: Centered Greeting + Wide Photo Button right above the input box
                        VStack(spacing: 0) {
                            Spacer()

                            // App Icon + Greeting Text
                            VStack(spacing: 20) {
                                Image("AppBrandIcon")
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 84, height: 84)
                                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                                    .shadow(color: AppTheme.primaryText.opacity(0.14), radius: 16, x: 0, y: 8)

                                Text("你好，\(appState.userProfile.displayName)！今天想聊点啥？")
                                    .font(.system(size: 23, weight: .bold, design: .rounded))
                                    .foregroundStyle(AppTheme.primaryText)
                                    .multilineTextAlignment(.center)
                                    .padding(.horizontal, 28)
                            }
                            .transition(.opacity.combined(with: .scale(scale: 0.88)))

                            Spacer()

                            // Wide Horizontal Photo Selection Button positioned directly above the input box
                            PhotosPicker(selection: $selectedPhotoItem, matching: .images, photoLibrary: .shared()) {
                                HStack(spacing: 12) {
                                    Image(systemName: "photo.on.rectangle.angled")
                                        .font(.system(size: 20, weight: .semibold))
                                        .foregroundStyle(.white)

                                    Text("从相册选择照片开始聊天")
                                        .font(.system(size: 17, weight: .semibold))
                                        .foregroundStyle(.white)

                                    Spacer()

                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundStyle(.white.opacity(0.85))
                                }
                                .padding(.horizontal, 22)
                                .frame(maxWidth: .infinity)
                                .frame(height: 56)
                                .background(
                                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                                        .fill(AppTheme.accentGradient)
                                )
                                .shadow(color: AppTheme.accent.opacity(0.28), radius: 14, x: 0, y: 7)
                            }
                            .buttonStyle(ScalePressButtonStyle())
                            .padding(.horizontal, 16)
                            .padding(.bottom, 12)
                            .matchedGeometryEffect(id: "photoPickerButton", in: photoFlowNamespace)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            if isInputFocused {
                                isInputFocused = false
                            }
                        }
                    }

                    // MARK: - Bottom Input Bar
                    bottomInputSection
                        .padding(.horizontal, 16)
                        .padding(.bottom, 12)
                }
                .frame(width: geo.size.width, height: geo.size.height)

                // MARK: - Photo Loading & Confirmation Overlay
                if appState.isLoadingPhoto || appState.pendingPhoto != nil {
                    photoConfirmationOverlay(screenWidth: geo.size.width, screenHeight: geo.size.height)
                        .zIndex(30)
                }

                // MARK: - Vertical Expanded Multi-Photo Gallery Overlay
                if isPhotoGalleryExpanded {
                    verticalPhotoGalleryOverlay(screenWidth: geo.size.width)
                        .zIndex(34)
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))
                }

                // MARK: - Single Photo Full-Screen Original-Ratio Preview Overlay
                if let zoomed = zoomedPhotoItem {
                    singlePhotoPreviewOverlay(item: zoomed, screenWidth: geo.size.width, screenHeight: geo.size.height)
                        .zIndex(38)
                        .transition(.opacity.combined(with: .scale(scale: 0.94)))
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
        }
        .onChange(of: selectedPhotoItem) { _, newItem in
            guard let newItem else { return }
            loadSelectedPhoto(from: newItem)
        }
    }

    // MARK: - Top Bar

    private var topBar: some View {
        HStack {
            // Relatively large top-left sidebar trigger with history icon
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                isInputFocused = false
                withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) {
                    appState.isSidebarOpen = true
                }
            } label: {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(AppTheme.primaryText)
                    .frame(width: 50, height: 50)
                    .background(AppTheme.cardSurface)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .shadow(color: AppTheme.primaryText.opacity(0.08), radius: 10, x: 0, y: 4)
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(AppTheme.subtleBorder, lineWidth: 1)
                    )
            }
            .buttonStyle(ScalePressButtonStyle())
            .accessibilityLabel("打开历史记录侧边栏")

            Spacer()

            // New Chat button when a photo is active
            if appState.hasConfirmedPhoto {
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    appState.startNewConversation()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "square.and.pencil")
                            .font(.system(size: 16, weight: .semibold))
                        Text("新对话")
                            .font(.system(size: 15, weight: .medium))
                    }
                    .foregroundStyle(AppTheme.primaryText)
                    .padding(.horizontal, 14)
                    .frame(height: 44)
                    .background(AppTheme.cardSurface)
                    .clipShape(Capsule())
                    .shadow(color: AppTheme.primaryText.opacity(0.06), radius: 8, x: 0, y: 3)
                    .overlay(
                        Capsule()
                            .stroke(AppTheme.subtleBorder, lineWidth: 1)
                    )
                }
                .buttonStyle(ScalePressButtonStyle())
                .transition(.opacity.combined(with: .scale(scale: 0.9)))
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 8)
        .padding(.bottom, 6)
    }

    // MARK: - Stacked Confirmed Photo Hero (Top 1/4 ~ 1/3 Height, Strictly Bounded Width)

    private func stackedPhotosHero(screenWidth: CGFloat, screenHeight: CGFloat) -> some View {
        let cardWidth = max(screenWidth - 40, 200)
        let cardHeight = min(max(screenHeight * 0.28, 200), 275)
        // Render up to the newest 4 photos in the physical stack (oldest at bottom, newest on top)
        let visiblePhotos = Array(appState.confirmedPhotos.suffix(4))
        let totalCount = visiblePhotos.count

        return ZStack {
            ForEach(Array(visiblePhotos.enumerated()), id: \.element.id) { index, item in
                let depthFromTop = totalCount - 1 - index // 0 = topmost newest photo
                let scale = max(0.86, 1.0 - CGFloat(depthFromTop) * 0.045)
                let yOffset = CGFloat(depthFromTop) * 11
                let rotation: Double = {
                    switch depthFromTop {
                    case 0: return 0
                    case 1: return -2.4
                    case 2: return 2.2
                    default: return -1.4
                    }
                }()

                BoundedFillImage(image: item.image, cornerRadius: 24)
                    .frame(width: cardWidth, height: cardHeight)
                    .overlay(
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .stroke(Color.white.opacity(depthFromTop == 0 ? 0.95 : 0.78), lineWidth: 3)
                    )
                    .shadow(
                        color: AppTheme.primaryText.opacity(depthFromTop == 0 ? 0.18 : 0.11),
                        radius: depthFromTop == 0 ? 18 : 10,
                        x: 0,
                        y: depthFromTop == 0 ? 10 : 6
                    )
                    .scaleEffect(scale)
                    .offset(y: yOffset)
                    .rotationEffect(.degrees(rotation))
                    .zIndex(Double(index))
            }

            // Stack count pill badge when multiple photos are stacked
            if appState.confirmedPhotos.count > 1 {
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        HStack(spacing: 5) {
                            Image(systemName: "photo.stack.fill")
                                .font(.system(size: 12, weight: .semibold))
                            Text("\(appState.confirmedPhotos.count) 张")
                                .font(.system(size: 13, weight: .semibold, design: .rounded))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(Color.black.opacity(0.55))
                        .background(.ultraThinMaterial.opacity(0.5))
                        .clipShape(Capsule())
                        .padding(12)
                    }
                }
                .frame(width: cardWidth, height: cardHeight)
                .zIndex(10)
            }
        }
        .frame(width: cardWidth, height: cardHeight + CGFloat(min(totalCount - 1, 3)) * 11)
        .contentShape(Rectangle())
        .onTapGesture {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            isInputFocused = false
            withAnimation(.spring(response: 0.44, dampingFraction: 0.84)) {
                if appState.confirmedPhotos.count > 1 {
                    isPhotoGalleryExpanded = true
                } else if let single = appState.confirmedPhotos.first {
                    zoomedPhotoItem = single
                }
            }
        }
    }

    // MARK: - Bottom Input Section

    private var bottomInputSection: some View {
        VStack(spacing: 8) {
            // Contextual slide-up cancel hint ONLY while voice recording
            if isVoiceRecording {
                HStack(spacing: 5) {
                    Image(systemName: isVoiceCancelling ? "xmark.circle.fill" : "arrow.up")
                        .font(.system(size: 12, weight: .semibold))
                    Text(isVoiceCancelling ? "松开取消语音输入" : "上滑可取消输入")
                        .font(.system(size: 13, weight: .medium))
                }
                .foregroundStyle(isVoiceCancelling ? Color(red: 0.86, green: 0.22, blue: 0.20) : AppTheme.secondaryText)
                .transition(.opacity.combined(with: .move(edge: .bottom)))
            }

            HStack(alignment: .center, spacing: 10) {
                // Input Box (Gray voice hint INSIDE white box; no mic icon on right)
                voiceCapableInputBox

                // Condensed Circular Photo Selection Button (after photo is confirmed)
                if appState.hasConfirmedPhoto {
                    PhotosPicker(selection: $selectedPhotoItem, matching: .images, photoLibrary: .shared()) {
                        Image(systemName: "photo.on.rectangle.angled")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 50, height: 50)
                            .background(
                                Circle()
                                    .fill(AppTheme.accentGradient)
                            )
                            .shadow(color: AppTheme.accent.opacity(0.28), radius: 10, x: 0, y: 4)
                    }
                    .buttonStyle(ScalePressButtonStyle())
                    .matchedGeometryEffect(id: "photoPickerButton", in: photoFlowNamespace)
                    .accessibilityLabel("添加更多照片")
                }
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.82), value: isInputFocused)
        .animation(.spring(response: 0.30, dampingFraction: 0.78), value: isVoiceRecording)
        .animation(.easeInOut(duration: 0.20), value: isVoiceCancelling)
    }

    private var voiceCapableInputBox: some View {
        let cancelGradient = LinearGradient(
            colors: [
                Color(red: 0.92, green: 0.27, blue: 0.25),
                Color(red: 0.80, green: 0.16, blue: 0.18)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )

        return ZStack {
            if isVoiceRecording {
                // Voice Input Active State UI (Turns Red when sliding up into cancel zone)
                HStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(Color.white.opacity(0.22))
                            .frame(width: 34, height: 34)
                        Image(systemName: isVoiceCancelling ? "xmark" : "mic.fill")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(.white)
                    }

                    if isVoiceCancelling {
                        Text("松开取消")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                    } else {
                        VoiceWaveformView()
                            .frame(height: 24)
                    }

                    Spacer(minLength: 4)

                    Text(isVoiceCancelling ? "已进入取消区域" : "松开结束")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.95))
                }
                .padding(.horizontal, 14)
                .frame(maxWidth: .infinity)
                .frame(height: 54)
                .background(isVoiceCancelling ? cancelGradient : AppTheme.accentGradient)
                .clipShape(RoundedRectangle(cornerRadius: 27, style: .continuous))
                .shadow(
                    color: (isVoiceCancelling ? Color(red: 0.85, green: 0.18, blue: 0.18) : AppTheme.accent).opacity(0.38),
                    radius: 14,
                    x: 0,
                    y: 5
                )
                .transition(.scale(scale: 0.96).combined(with: .opacity))
            } else {
                // Normal Text Input State UI — Gray voice-input hint INSIDE the white box; NO mic icon on right
                HStack(spacing: 10) {
                    TextField(
                        "",
                        text: $messageText,
                        prompt: Text(isInputFocused ? "说点什么，聊聊这张照片..." : "长按输入框可进行语音输入")
                            .foregroundStyle(Color.gray.opacity(0.78))
                    )
                    .focused($isInputFocused)
                    .font(.system(size: 16))
                    .foregroundStyle(AppTheme.primaryText)
                    .tint(AppTheme.accent)
                    .submitLabel(.send)
                    .onSubmit {
                        messageText = ""
                        isInputFocused = false
                    }

                    if !messageText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            messageText = ""
                            isInputFocused = false
                        } label: {
                            Image(systemName: "arrow.up")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 32, height: 32)
                                .background(AppTheme.accentGradient)
                                .clipShape(Circle())
                        }
                        .transition(.scale.combined(with: .opacity))
                    }
                }
                .padding(.horizontal, 18)
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .background(AppTheme.cardSurface)
                .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 26, style: .continuous)
                        .stroke(
                            isInputFocused ? AppTheme.accent.opacity(0.7) : AppTheme.subtleBorder,
                            lineWidth: isInputFocused ? 1.5 : 1
                        )
                )
                .shadow(color: AppTheme.primaryText.opacity(0.06), radius: 10, x: 0, y: 4)
            }
        }
        // When unfocused, intercept Tap (to focus text input) vs Long-Press + Slide Up (to voice record / cancel)
        .overlay {
            if !isInputFocused {
                RoundedRectangle(cornerRadius: 27, style: .continuous)
                    .fill(Color.clear)
                    .contentShape(RoundedRectangle(cornerRadius: 27, style: .continuous))
                    .onTapGesture {
                        isInputFocused = true
                    }
                    .simultaneousGesture(
                        LongPressGesture(minimumDuration: 0.28)
                            .sequenced(before: DragGesture(minimumDistance: 0))
                            .onChanged { value in
                                switch value {
                                case .second(true, let drag):
                                    if !isVoiceRecording {
                                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                        withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
                                            isVoiceRecording = true
                                            isVoiceCancelling = false
                                        }
                                    }
                                    let shouldCancel = (drag?.translation.height ?? 0) < -48
                                    if shouldCancel != isVoiceCancelling {
                                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                        withAnimation(.easeInOut(duration: 0.18)) {
                                            isVoiceCancelling = shouldCancel
                                        }
                                    }
                                default:
                                    break
                                }
                            }
                            .onEnded { _ in
                                if isVoiceRecording {
                                    UIImpactFeedbackGenerator(style: isVoiceCancelling ? .rigid : .light).impactOccurred()
                                    withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) {
                                        isVoiceRecording = false
                                        isVoiceCancelling = false
                                    }
                                }
                            }
                    )
            }
        }
    }

    // MARK: - Photo Loading & Confirmation Overlay (Strictly Bounded Width for Any Aspect Ratio)

    private func photoConfirmationOverlay(screenWidth: CGFloat, screenHeight: CGFloat) -> some View {
        let cardWidth = max(screenWidth - 44, 240)
        let imageMaxWidth = cardWidth - 40
        let imageMaxHeight = min(screenHeight * 0.40, 340)

        return ZStack {
            Color.black.opacity(0.42)
                .background(.ultraThinMaterial)
                .ignoresSafeArea()

            VStack(spacing: 22) {
                if appState.isLoadingPhoto {
                    VStack(spacing: 18) {
                        ProgressView()
                            .scaleEffect(1.35)
                            .tint(AppTheme.accent)

                        Text("正在加载照片...")
                            .font(.system(size: 17, weight: .semibold, design: .rounded))
                            .foregroundStyle(AppTheme.primaryText)
                    }
                    .frame(width: min(cardWidth, 300), height: 210)
                    .background(AppTheme.cardSurface)
                    .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                    .shadow(color: .black.opacity(0.16), radius: 24, y: 12)
                    .transition(.scale(scale: 0.92).combined(with: .opacity))
                } else if let pending = appState.pendingPhoto {
                    VStack(spacing: 20) {
                        VStack(spacing: 6) {
                            Text("确认聊聊这张照片吗？")
                                .font(.system(size: 21, weight: .bold, design: .rounded))
                                .foregroundStyle(AppTheme.primaryText)
                            Text("确认后照片会置顶，随时可以开始对话")
                                .font(.system(size: 14))
                                .foregroundStyle(AppTheme.secondaryText)
                        }

                        // Original aspect ratio inside strict width & height bounds (never overflows!)
                        Image(uiImage: pending)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: imageMaxWidth, maxHeight: imageMaxHeight)
                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .shadow(color: AppTheme.primaryText.opacity(0.12), radius: 12, y: 6)

                        HStack(spacing: 12) {
                            Button {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                withAnimation(.spring(response: 0.36, dampingFraction: 0.85)) {
                                    appState.pendingPhoto = nil
                                    selectedPhotoItem = nil
                                }
                            } label: {
                                Text("重新选择")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(AppTheme.primaryText)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 52)
                                    .background(AppTheme.background)
                                    .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 15, style: .continuous)
                                            .stroke(AppTheme.subtleBorder, lineWidth: 1)
                                    )
                            }
                            .buttonStyle(ScalePressButtonStyle())

                            Button {
                                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                confirmSelectedPhoto()
                            } label: {
                                Text("确认照片")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 52)
                                    .background(AppTheme.accentGradient)
                                    .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                                    .shadow(color: AppTheme.accent.opacity(0.28), radius: 10, y: 5)
                            }
                            .buttonStyle(ScalePressButtonStyle())
                        }
                    }
                    .padding(20)
                    .frame(width: cardWidth)
                    .background(AppTheme.cardSurface)
                    .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                    .shadow(color: .black.opacity(0.18), radius: 30, y: 14)
                    .transition(.scale(scale: 0.92).combined(with: .opacity))
                }
            }
        }
        .transition(.opacity)
    }

    // MARK: - Vertical Expanded Multi-Photo Gallery Overlay

    private func verticalPhotoGalleryOverlay(screenWidth: CGFloat) -> some View {
        let itemMaxWidth = max(screenWidth - 44, 220)
        // Newest photo first so top-of-stack is immediately visible
        let orderedPhotos = Array(appState.confirmedPhotos.reversed())

        return ZStack {
            // Tap dimmed background directly to exit
            Color.black.opacity(0.72)
                .background(.ultraThinMaterial)
                .ignoresSafeArea()
                .onTapGesture {
                    dismissPhotoGallery()
                }

            VStack(spacing: 0) {
                // Top Bar with optional left exit button + count title
                HStack {
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        dismissPhotoGallery()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 16, weight: .semibold))
                            Text("返回")
                                .font(.system(size: 16, weight: .medium))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .frame(height: 40)
                        .background(Color.white.opacity(0.16))
                        .clipShape(Capsule())
                    }
                    .buttonStyle(ScalePressButtonStyle())

                    Spacer()

                    Text("共 \(appState.confirmedPhotos.count) 张照片")
                        .font(.system(size: 17, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)

                    Spacer()

                    Color.clear.frame(width: 78, height: 40)
                }
                .padding(.horizontal, 18)
                .padding(.top, 10)
                .padding(.bottom, 12)

                // Vertically Fanned Photos
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(spacing: 18) {
                        ForEach(orderedPhotos) { item in
                            Image(uiImage: item.image)
                                .resizable()
                                .scaledToFit()
                                .frame(maxWidth: itemMaxWidth)
                                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                                        .stroke(Color.white.opacity(0.22), lineWidth: 1)
                                )
                                .shadow(color: Color.black.opacity(0.32), radius: 16, x: 0, y: 8)
                                .onTapGesture {
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) {
                                        zoomedPhotoItem = item
                                    }
                                }
                        }
                    }
                    .padding(.horizontal, 22)
                    .padding(.top, 8)
                    .padding(.bottom, 40)
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .interactiveEdgeDismiss(isEnabled: zoomedPhotoItem == nil) {
            dismissPhotoGallery()
        }
    }

    // MARK: - Single Photo Full-Screen Original-Ratio Preview Overlay

    private func singlePhotoPreviewOverlay(item: PhotoCardItem, screenWidth: CGFloat, screenHeight: CGFloat) -> some View {
        ZStack {
            // Tap anywhere on the backdrop to exit directly
            Color.black.opacity(0.92)
                .ignoresSafeArea()
                .onTapGesture {
                    dismissSinglePreview()
                }

            // Original Aspect Ratio Image (strictly bounded within screen)
            Image(uiImage: item.image)
                .resizable()
                .scaledToFit()
                .frame(maxWidth: screenWidth - 16, maxHeight: screenHeight - 120)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .shadow(color: Color.black.opacity(0.45), radius: 24, y: 8)
                .onTapGesture {
                    dismissSinglePreview()
                }

            // Optional Top-Left Close/Back Button
            VStack {
                HStack {
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        dismissSinglePreview()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 16, weight: .semibold))
                            Text("返回")
                                .font(.system(size: 16, weight: .medium))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .frame(height: 40)
                        .background(Color.white.opacity(0.18))
                        .clipShape(Capsule())
                    }
                    .buttonStyle(ScalePressButtonStyle())

                    Spacer()
                }
                .padding(.horizontal, 18)
                .padding(.top, 10)

                Spacer()
            }
        }
        .interactiveEdgeDismiss {
            dismissSinglePreview()
        }
    }

    // MARK: - Actions

    private func dismissPhotoGallery() {
        withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) {
            isPhotoGalleryExpanded = false
        }
    }

    private func dismissSinglePreview() {
        withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) {
            zoomedPhotoItem = nil
        }
    }

    private func loadSelectedPhoto(from item: PhotosPickerItem) {
        isInputFocused = false
        withAnimation(.easeInOut(duration: 0.22)) {
            appState.isLoadingPhoto = true
        }

        Task {
            let startTime = Date()
            let data = try? await item.loadTransferable(type: Data.self)
            let uiImage = data.flatMap { UIImage(data: $0) }

            let elapsed = Date().timeIntervalSince(startTime)
            if elapsed < 0.30 {
                try? await Task.sleep(nanoseconds: UInt64((0.30 - elapsed) * 1_000_000_000))
            }

            await MainActor.run {
                withAnimation(.spring(response: 0.44, dampingFraction: 0.84)) {
                    appState.isLoadingPhoto = false
                    appState.pendingPhoto = uiImage
                }
                selectedPhotoItem = nil
            }
        }
    }

    private func confirmSelectedPhoto() {
        guard let photo = appState.pendingPhoto else { return }
        withAnimation(.spring(response: 0.60, dampingFraction: 0.84)) {
            appState.appendConfirmedPhoto(photo)
            appState.pendingPhoto = nil
        }
    }
}

// MARK: - Strictly Bounded Fill Image (Prevents Wide/Landscape Images from Shifting Layout)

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

// MARK: - Animated Voice Waveform

private struct VoiceWaveformView: View {
    private let barCount = 12

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.08)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            HStack(spacing: 4) {
                ForEach(0..<barCount, id: \.self) { index in
                    let wave = abs(sin(t * 5.2 + Double(index) * 0.62))
                    let height = 6 + CGFloat(wave) * 18
                    Capsule()
                        .fill(Color.white.opacity(0.92))
                        .frame(width: 3.5, height: height)
                }
            }
        }
    }
}
