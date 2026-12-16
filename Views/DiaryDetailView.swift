import SwiftUI

private struct DiaryPhotoPreview {
    let images: [UIImage]
    let initialIndex: Int
}

struct DiaryDetailView: View {
    @Bindable var appState: AppState
    let diaryID: UUID
    var onPhotoPreviewChanged: ((Bool) -> Void)? = nil
    let onBack: () -> Void

    @State private var editInstruction: String = ""
    @State private var toastMessage: String? = nil
    @State private var zoomedPhotoPreview: DiaryPhotoPreview? = nil

    private var tts: TextToSpeechService { TextToSpeechService.shared }

    private var diary: DiaryEntry? {
        appState.diaries.first(where: { $0.id == diaryID })
    }

    var body: some View {
        ZStack {
            // Full-bleed edge-to-edge warm paper background
            AppTheme.background
                .ignoresSafeArea()

            GeometryReader { geo in
                if let entry = diary {
                    let photos = entry.photoFilenames.compactMap { LocalMemoirStore.loadPhoto(filename: $0) }
                    let speakKey = "diary_\(entry.id.uuidString)"
                    let isSpeaking = tts.speakingID == speakKey
                    let isLoadingVoice = tts.loadingID == speakKey

                    VStack(spacing: 0) {
                        // MARK: - Refined Top Navigation Bar
                        HStack(spacing: 10) {
                            Button {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                tts.stop()
                                dismissKeyboard()
                                onBack()
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: "chevron.left")
                                        .font(.system(size: 17, weight: .semibold))
                                    Text("返回")
                                        .font(.system(size: 17, weight: .semibold))
                                }
                                .foregroundStyle(AppTheme.primaryText)
                                .padding(.horizontal, 14)
                                .frame(height: 44)
                                .background(AppTheme.cardSurface)
                                .clipShape(Capsule())
                                .overlay(
                                    Capsule().strokeBorder(AppTheme.cardBorder, lineWidth: 1)
                                )
                            }
                            .buttonStyle(ScalePressButtonStyle())

                            Spacer()

                            // Warm Neural TTS read-aloud button
                            Button {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                tts.toggleSpeak(id: speakKey, text: entry.fullReadableText)
                            } label: {
                                HStack(spacing: 5) {
                                    if isLoadingVoice {
                                        ProgressView()
                                            .scaleEffect(0.75)
                                            .tint(AppTheme.accent)
                                    } else {
                                        Image(systemName: isSpeaking ? "stop.circle.fill" : "speaker.wave.2")
                                            .font(.system(size: 15, weight: .semibold))
                                    }
                                    Text(isLoadingVoice ? "准备中" : (isSpeaking ? "停止" : "听日记"))
                                        .font(.system(size: 15.5, weight: .semibold))
                                }
                                .foregroundStyle(isSpeaking ? .white : AppTheme.accent)
                                .padding(.horizontal, 13)
                                .frame(height: 44)
                                .background(isSpeaking ? AppTheme.accent : AppTheme.accentSoftFill)
                                .clipShape(Capsule())
                            }
                            .buttonStyle(ScalePressButtonStyle())

                            // Share .docx button
                            if let docxURL = appState.ensureDocxURL(for: entry.id) {
                                ShareLink(
                                    item: docxURL,
                                    subject: Text(entry.title),
                                    message: Text("分享一篇回忆日记：《\(entry.title)》")
                                ) {
                                    HStack(spacing: 5) {
                                        Image(systemName: "square.and.arrow.up")
                                            .font(.system(size: 15, weight: .semibold))
                                        Text("分享")
                                            .font(.system(size: 15.5, weight: .semibold))
                                    }
                                    .foregroundStyle(AppTheme.primaryText)
                                    .padding(.horizontal, 14)
                                    .frame(height: 44)
                                    .background(AppTheme.cardSurface)
                                    .clipShape(Capsule())
                                    .overlay(
                                        Capsule().strokeBorder(AppTheme.cardBorder, lineWidth: 1)
                                    )
                                }
                                .buttonStyle(ScalePressButtonStyle())
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 10)
                        .padding(.bottom, 10)

                        // MARK: - Editorial Diary Article + Bottom Revision Composer
                        ScrollViewReader { proxy in
                            ScrollView(.vertical, showsIndicators: false) {
                                VStack(alignment: .leading, spacing: 22) {
                                    // a. Editorial Title & Quiet Metadata Line
                                    VStack(alignment: .leading, spacing: 10) {
                                        Text(entry.title)
                                            .font(.system(size: 27, weight: .bold, design: .rounded))
                                            .foregroundStyle(AppTheme.primaryText)
                                            .lineSpacing(5)
                                            .fixedSize(horizontal: false, vertical: true)

                                        if !entry.shootingTime.isEmpty || !entry.location.isEmpty {
                                            HStack(spacing: 8) {
                                                if !entry.shootingTime.isEmpty {
                                                    Label(entry.shootingTime, systemImage: "calendar")
                                                        .font(.system(size: 15, weight: .medium))
                                                        .foregroundStyle(AppTheme.accent)
                                                }
                                                if !entry.shootingTime.isEmpty && !entry.location.isEmpty {
                                                    Text("·")
                                                        .foregroundStyle(AppTheme.secondaryText.opacity(0.6))
                                                }
                                                if !entry.location.isEmpty {
                                                    Label(entry.location, systemImage: "mappin.and.ellipse")
                                                        .font(.system(size: 15, weight: .medium))
                                                        .foregroundStyle(AppTheme.secondaryText)
                                                }
                                            }
                                        }

                                        Rectangle()
                                            .fill(AppTheme.subtleBorder)
                                            .frame(height: 1)
                                            .padding(.top, 6)
                                    }
                                    .padding(.horizontal, 20)
                                    .padding(.top, 6)

                                    // b. Original User Photos (Minimal cropping, clean editorial frame, pinch-to-zoom on tap)
                                    if !photos.isEmpty {
                                        diaryPhotosSection(photos: photos, screenWidth: geo.size.width)
                                            .padding(.horizontal, 16)
                                    }

                                    // c. Memoir Body Paragraphs (Clean paper sheet, effortless large typography)
                                    VStack(alignment: .leading, spacing: 20) {
                                        ForEach(Array(entry.paragraphs.enumerated()), id: \.offset) { _, paragraph in
                                            Text("　　\(paragraph)")
                                                .font(.system(size: 20.5, weight: .regular))
                                                .foregroundStyle(AppTheme.primaryText)
                                                .lineSpacing(9)
                                                .fixedSize(horizontal: false, vertical: true)
                                        }
                                    }
                                    .padding(.horizontal, 20)
                                    .padding(.vertical, 22)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(AppTheme.cardSurface)
                                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                                            .strokeBorder(AppTheme.cardBorder, lineWidth: 1)
                                    )
                                    .padding(.horizontal, 16)

                                    // d. Bottom Revision Section (Quiet, refined, zero AI-template clutter)
                                    bottomAIRevisionSection(entry: entry)
                                        .padding(.horizontal, 16)
                                        .padding(.top, 4)
                                        .padding(.bottom, 42)
                                        .id("diary_editor_bottom")
                                }
                            }
                            .scrollBounceBehavior(.always)
                            .scrollDismissesKeyboard(.interactively)
                            .onChange(of: entry.revisionHistory.count) { _, _ in
                                withAnimation(.easeOut(duration: 0.28)) {
                                    proxy.scrollTo("diary_editor_bottom", anchor: .bottom)
                                }
                            }
                            .onChange(of: appState.isRevisingDiary) { _, _ in
                                withAnimation(.easeOut(duration: 0.28)) {
                                    proxy.scrollTo("diary_editor_bottom", anchor: .bottom)
                                }
                            }
                        }
                    }
                } else {
                    VStack(spacing: 16) {
                        Text("未找到这篇日记")
                            .font(.system(size: 19, weight: .semibold))
                            .foregroundStyle(AppTheme.secondaryText)
                        Button("返回") {
                            onBack()
                        }
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(AppTheme.accent)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }

            if let toast = toastMessage {
                VStack {
                    Text(toast)
                        .font(.system(size: 15.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 11)
                        .background(AppTheme.primaryText.opacity(0.90))
                        .clipShape(Capsule())
                        .padding(.top, 68)
                    Spacer()
                }
                .transition(.move(edge: .top).combined(with: .opacity))
                .zIndex(20)
            }

            // Full-Bleed Multi-Photo Zoomable Preview
            if let preview = zoomedPhotoPreview {
                ZoomableFullScreenPhotoOverlay(
                    images: preview.images,
                    initialIndex: preview.initialIndex
                ) {
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
                        zoomedPhotoPreview = nil
                    }
                }
                .zIndex(40)
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
        }
        .onChange(of: zoomedPhotoPreview != nil) { _, isOpen in
            onPhotoPreviewChanged?(isOpen)
        }
        .onDisappear {
            onPhotoPreviewChanged?(false)
        }
    }

    // MARK: - Photos Section

    @ViewBuilder
    private func diaryPhotosSection(photos: [UIImage], screenWidth: CGFloat) -> some View {
        let contentWidth = max(screenWidth - 32, 220)

        if photos.count == 1, let single = photos.first {
            let aspect = single.size.width / max(single.size.height, 1)
            let naturalHeight = contentWidth / max(aspect, 0.3)
            let clampedHeight = min(max(naturalHeight, 210), 420)

            diaryPhotoCard(image: single, allPhotos: photos, index: 0, width: contentWidth, height: clampedHeight)
        } else {
            VStack(spacing: 10) {
                if let first = photos.first {
                    let aspect = first.size.width / max(first.size.height, 1)
                    let clampedHeight = min(max(contentWidth / max(aspect, 0.4), 205), 330)
                    diaryPhotoCard(image: first, allPhotos: photos, index: 0, width: contentWidth, height: clampedHeight)
                }

                let remaining = Array(photos.dropFirst())
                if remaining.count == 1, let second = remaining.first {
                    let aspect = second.size.width / max(second.size.height, 1)
                    let clampedHeight = min(max(contentWidth / max(aspect, 0.4), 195), 310)
                    diaryPhotoCard(image: second, allPhotos: photos, index: 1, width: contentWidth, height: clampedHeight)
                } else {
                    let tileWidth = (contentWidth - 10) / 2
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                        ForEach(Array(remaining.enumerated()), id: \.offset) { offset, img in
                            diaryPhotoCard(image: img, allPhotos: photos, index: offset + 1, width: tileWidth, height: tileWidth * 0.85)
                        }
                    }
                }
            }
        }
    }

    private func diaryPhotoCard(
        image: UIImage,
        allPhotos: [UIImage],
        index: Int,
        width: CGFloat,
        height: CGFloat
    ) -> some View {
        Color.clear
            .overlay(
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            )
            .clipped()
            .frame(width: width, height: height)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(AppTheme.cardBorder, lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.06), radius: 10, x: 0, y: 4)
            .contentShape(Rectangle())
            .onTapGesture {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) {
                    zoomedPhotoPreview = DiaryPhotoPreview(images: allPhotos, initialIndex: index)
                }
            }
    }

    // MARK: - Bottom Revision Section

    private func bottomAIRevisionSection(entry: DiaryEntry) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("修改这篇日记")
                    .font(.system(size: 18.5, weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.primaryText)
                Text("说话或打字告诉我要改的地方，文档会自动同步更新")
                    .font(.system(size: 14))
                    .foregroundStyle(AppTheme.secondaryText)
            }

            if !entry.revisionHistory.isEmpty {
                VStack(spacing: 10) {
                    ForEach(entry.revisionHistory) { msg in
                        if msg.role == .user {
                            HStack {
                                Spacer(minLength: 44)
                                Text(msg.text)
                                    .font(.system(size: 16.5, weight: .medium))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 10)
                                    .background(AppTheme.accent)
                                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            }
                        } else {
                            HStack {
                                Text(msg.text)
                                    .font(.system(size: 16.5))
                                    .foregroundStyle(AppTheme.primaryText)
                                    .lineSpacing(4)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 10)
                                    .background(AppTheme.surfaceMuted)
                                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                Spacer(minLength: 28)
                            }
                        }
                    }
                }
            }

            if appState.isRevisingDiary {
                HStack(spacing: 9) {
                    ProgressView()
                        .tint(AppTheme.accent)
                    Text("正在为您修改日记...")
                        .font(.system(size: 15.5, weight: .medium))
                        .foregroundStyle(AppTheme.secondaryText)
                }
                .padding(.vertical, 4)
            }

            VoiceCapableInputBar(
                text: $editInstruction,
                placeholderFocused: "例如：把时间改成前年秋天、多写一点细节...",
                placeholderIdle: "长按说话或点击打字修改日记",
                isDisabled: appState.isRevisingDiary,
                onSubmit: { instruction, _ in
                    Task {
                        await appState.reviseDiary(diaryID: entry.id, instruction: instruction)
                    }
                },
                onVoiceTranscriptReady: { transcript in
                    appState.presentVoiceReview(
                        transcript: transcript,
                        confirmButtonTitle: "确认修改",
                        customContext: "当前正在修改日记《\(entry.title)》，拍摄时间：\(entry.shootingTime)，地点：\(entry.location)。"
                    ) { confirmedInstruction in
                        Task {
                            await appState.reviseDiary(diaryID: entry.id, instruction: confirmedInstruction)
                        }
                    }
                },
                onRecordingStateChanged: { recording in
                    appState.isVoiceRecordingActive = recording
                },
                onToastMessage: { msg in
                    showToast(msg)
                }
            )
        }
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(AppTheme.cardSurface)
                .overlay(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .strokeBorder(AppTheme.cardBorder, lineWidth: 1)
                )
        )
    }

    private func dismissKeyboard() {
        UIApplication.dismissKeyboard()
    }

    private func showToast(_ text: String) {
        withAnimation(.spring(response: 0.34, dampingFraction: 0.85)) {
            toastMessage = text
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            if toastMessage == text {
                withAnimation(.easeOut(duration: 0.25)) {
                    toastMessage = nil
                }
            }
        }
    }
}
