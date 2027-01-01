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

    // On-device Video Postcard (.mp4) export state
    @State private var isExportingVideo: Bool = false
    @State private var videoExportProgress: Double = 0.0
    @State private var videoExportStatus: String = ""
    @State private var sharedVideoItem: ShareableFileItem? = nil

    private var tts: TextToSpeechService { TextToSpeechService.shared }
    private var fontSettings: AppFontSettings { AppFontSettings.shared }
    private var languageSettings: AppLanguageSettings { AppLanguageSettings.shared }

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
                        HStack(spacing: 6) {
                            Button {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                tts.stop()
                                dismissKeyboard()
                                onBack()
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "chevron.left")
                                        .font(.system(size: 16, weight: .semibold))
                                    Text(L("返回", "Back"))
                                        .font(.system(size: 16, weight: .semibold))
                                        .lineLimit(1)
                                }
                                .foregroundStyle(AppTheme.primaryText)
                                .padding(.horizontal, 12)
                                .frame(height: 44)
                                .background(AppTheme.cardSurface)
                                .clipShape(Capsule())
                                .overlay(
                                    Capsule().strokeBorder(AppTheme.cardBorder, lineWidth: 1)
                                )
                            }
                            .buttonStyle(ScalePressButtonStyle())
                            .fixedSize(horizontal: true, vertical: false)

                            Spacer(minLength: 2)

                            // Fast Pipelined Neural TTS read-aloud button
                            Button {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                tts.toggleSpeak(id: speakKey, text: entry.fullReadableText)
                            } label: {
                                HStack(spacing: 4) {
                                    if isLoadingVoice {
                                        ProgressView()
                                            .scaleEffect(0.75)
                                            .tint(AppTheme.accent)
                                    } else {
                                        Image(systemName: isSpeaking ? "stop.circle.fill" : "speaker.wave.2")
                                            .font(.system(size: 14, weight: .semibold))
                                    }
                                    Text(isLoadingVoice
                                         ? L("准备", "Wait")
                                         : (isSpeaking ? L("停止", "Stop") : L("听日记", "Listen")))
                                        .font(.system(size: 14, weight: .semibold))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.82)
                                }
                                .foregroundStyle(isSpeaking ? .white : AppTheme.accent)
                                .padding(.horizontal, 10)
                                .frame(height: 44)
                                .background(isSpeaking ? AppTheme.accent : AppTheme.accentSoftFill)
                                .clipShape(Capsule())
                            }
                            .buttonStyle(ScalePressButtonStyle())
                            .fixedSize(horizontal: true, vertical: false)

                            // On-device Video Postcard (.mp4) export button
                            Button {
                                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                tts.stop()
                                dismissKeyboard()
                                exportWeChatVideo(entry: entry, photos: photos)
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "film")
                                        .font(.system(size: 13.5, weight: .semibold))
                                    Text(L("发视频", "Video"))
                                        .font(.system(size: 14, weight: .bold))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.82)
                                }
                                .foregroundStyle(.white)
                                .padding(.horizontal, 10)
                                .frame(height: 44)
                                .background(AppTheme.accentGradient)
                                .clipShape(Capsule())
                                .shadow(color: AppTheme.accent.opacity(0.24), radius: 6, y: 2)
                            }
                            .buttonStyle(ScalePressButtonStyle())
                            .fixedSize(horizontal: true, vertical: false)
                            .disabled(isExportingVideo)
                            .accessibilityLabel(L("合成微信有声回忆短视频并分享给家人", "Create narrated memoir video to share with family"))

                            // Share / Export PDF button
                            if let pdfURL = appState.ensurePDFURL(for: entry.id) {
                                ShareLink(
                                    item: pdfURL,
                                    subject: Text(entry.title),
                                    message: Text(L("分享一篇回忆日记 PDF：《\(entry.title)》", "Sharing a memoir diary PDF: \"\(entry.title)\""))
                                ) {
                                    HStack(spacing: 4) {
                                        Image(systemName: "doc.richtext")
                                            .font(.system(size: 13.5, weight: .semibold))
                                        Text("PDF")
                                            .font(.system(size: 14, weight: .semibold))
                                            .lineLimit(1)
                                    }
                                    .foregroundStyle(AppTheme.primaryText)
                                    .padding(.horizontal, 10)
                                    .frame(height: 44)
                                    .background(AppTheme.cardSurface)
                                    .clipShape(Capsule())
                                    .overlay(
                                        Capsule().strokeBorder(AppTheme.cardBorder, lineWidth: 1)
                                    )
                                }
                                .buttonStyle(ScalePressButtonStyle())
                                .fixedSize(horizontal: true, vertical: false)
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.top, 10)
                        .padding(.bottom, 10)
                        .frame(width: geo.size.width)

                        // MARK: - Handcrafted Keepsake Editorial Diary Sheet + Bottom Revision Composer
                        ScrollViewReader { proxy in
                            ScrollView(.vertical, showsIndicators: false) {
                                VStack(alignment: .leading, spacing: 20) {
                                    // Main Keepsake Paper Sheet (ornaments + header + interleaved photos & story + seal)
                                    keepsakePaperSheet(entry: entry, photos: photos, screenWidth: geo.size.width)
                                        .padding(.horizontal, 14)
                                        .padding(.top, 4)

                                    // Bottom Revision Section
                                    bottomAIRevisionSection(entry: entry)
                                        .padding(.horizontal, 14)
                                        .padding(.bottom, 56)
                                        .id("diary_editor_bottom")
                                }
                                .frame(width: geo.size.width, alignment: .leading)
                            }
                            .frame(width: geo.size.width)
                            .clipped()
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
                    .frame(width: geo.size.width, height: geo.size.height)
                } else {
                    VStack(spacing: 16) {
                        Text(L("未找到这篇日记", "Diary Not Found"))
                            .font(.system(size: 19, weight: .semibold))
                            .foregroundStyle(AppTheme.secondaryText)
                        Button(L("返回", "Back")) {
                            onBack()
                        }
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(AppTheme.accent)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .ignoresSafeArea(.container, edges: .bottom)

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

            // On-device Video Postcard Export Progress Overlay
            if isExportingVideo {
                ZStack {
                    Color.black.opacity(0.42)
                        .ignoresSafeArea()
                    VStack(spacing: 14) {
                        ProgressView(value: videoExportProgress)
                            .tint(AppTheme.accent)
                            .frame(width: 210)
                        Text(videoExportStatus.isEmpty ? L("正在制作有声回忆短视频...", "Creating memoir video...") : videoExportStatus)
                            .font(.system(size: 17, weight: .bold, design: .rounded))
                            .foregroundStyle(AppTheme.primaryText)
                            .multilineTextAlignment(.center)
                        Text(L("正在手机本地为您合成微信有声短视频，片刻即好", "Rendering your narrated memoir video on-device — just a moment"))
                            .font(.system(size: 13.5))
                            .foregroundStyle(AppTheme.secondaryText)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.horizontal, 26)
                    .padding(.vertical, 24)
                    .background(AppTheme.cardSurface)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .strokeBorder(AppTheme.cardBorder, lineWidth: 1)
                    )
                    .shadow(color: .black.opacity(0.18), radius: 22, y: 10)
                    .padding(.horizontal, 34)
                }
                .transition(.opacity)
                .zIndex(50)
            }
        }
        .sheet(item: $sharedVideoItem) { item in
            ShareSheetView(items: [item.url])
        }
        .onChange(of: zoomedPhotoPreview != nil) { _, isOpen in
            onPhotoPreviewChanged?(isOpen)
        }
        .onDisappear {
            onPhotoPreviewChanged?(false)
        }
    }

    // MARK: - Handcrafted Keepsake Memoir Paper Sheet

    @ViewBuilder
    private func keepsakePaperSheet(entry: DiaryEntry, photos: [UIImage], screenWidth: CGFloat) -> some View {
        let cardWidth = max(screenWidth - 28, 260)
        let innerWidth = max(cardWidth - 40, 220)
        let blocks = buildInterleavedBlocks(paragraphs: entry.paragraphs, photos: photos)

        VStack(alignment: .leading, spacing: 22) {
                // 1. Editorial Eyebrow & Keepsake Seal
                HStack(alignment: .center) {
                    HStack(spacing: 6) {
                        Image(systemName: "sparkle")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(AppTheme.accent.opacity(0.85))
                        Text(L("光阴手记 · 珍藏回忆", "TIMELESS NOTES · CHERISHED MEMORY"))
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .tracking(languageSettings.isEnglish ? 0.8 : 1.6)
                            .foregroundStyle(AppTheme.accent.opacity(0.88))
                            .lineLimit(1)
                            .minimumScaleFactor(0.80)
                    }

                    Spacer()

                    // Traditional small terracotta memory seal
                    Text(L("忆", "M"))
                        .font(.system(size: 13.5, weight: .bold, design: .serif))
                        .foregroundStyle(.white)
                        .frame(width: 26, height: 26)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(AppTheme.accent.opacity(0.88))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.35), lineWidth: 0.7)
                                .padding(2)
                        )
                        .rotationEffect(.degrees(3))
                }

                // 2. Editorial Title & Vintage Metadata Stamp Badges
                VStack(alignment: .leading, spacing: 12) {
                    Text(entry.title)
                        .font(.system(size: fontSettings.scaled(26.5), weight: .bold, design: .rounded))
                        .foregroundStyle(AppTheme.primaryText)
                        .lineSpacing(5)
                        .fixedSize(horizontal: false, vertical: true)

                    if !entry.shootingTime.isEmpty || !entry.location.isEmpty {
                        if fontSettings.scale >= 1.25 {
                            VStack(alignment: .leading, spacing: 6) {
                                metadataTimeBadge(entry.shootingTime)
                                metadataLocationBadge(entry.location)
                            }
                        } else {
                            ViewThatFits(in: .horizontal) {
                                HStack(spacing: 8) {
                                    metadataTimeBadge(entry.shootingTime)
                                    metadataLocationBadge(entry.location)
                                }
                                VStack(alignment: .leading, spacing: 6) {
                                    metadataTimeBadge(entry.shootingTime)
                                    metadataLocationBadge(entry.location)
                                }
                            }
                        }
                    }

                    if !entry.peopleTags.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                Image(systemName: "person.2.fill")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(AppTheme.accent.opacity(0.85))
                                ForEach(entry.peopleTags, id: \.self) { person in
                                    Text(person)
                                        .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                                        .foregroundStyle(AppTheme.primaryText)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 4)
                                        .background(AppTheme.surfaceMuted)
                                        .clipShape(Capsule())
                                }
                            }
                        }
                    }

                    // Ornamental diamond hairline divider
                    ornamentalDivider
                        .padding(.top, 4)
                }

                // 2.5 Preserved Authentic Elder Voice Phonograph Bar (when voice clips exist)
                if !entry.availableVoiceClips.isEmpty {
                    OriginalVoicePlayerBar(clips: entry.availableVoiceClips)
                }

                // 3. Interleaved Photos & Narrative Paragraphs
                ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                    switch block {
                    case .heroPhoto(let idx):
                        polaroidPhotoCard(
                            image: photos[idx],
                            allPhotos: photos,
                            index: idx,
                            width: innerWidth,
                            maxHeight: 330,
                            tiltDegrees: -0.5
                        )

                    case .interleavedPhoto(let idx):
                        polaroidPhotoCard(
                            image: photos[idx],
                            allPhotos: photos,
                            index: idx,
                            width: innerWidth,
                            maxHeight: 280,
                            tiltDegrees: idx.isMultiple(of: 2) ? -0.6 : 0.6
                        )

                    case .photoPair(let leftIdx, let rightIdx):
                        let tileWidth = (innerWidth - 12) / 2
                        HStack(spacing: 12) {
                            compactPolaroidTile(
                                image: photos[leftIdx],
                                allPhotos: photos,
                                index: leftIdx,
                                width: tileWidth,
                                tiltDegrees: -0.8
                            )
                            compactPolaroidTile(
                                image: photos[rightIdx],
                                allPhotos: photos,
                                index: rightIdx,
                                width: tileWidth,
                                tiltDegrees: 0.8
                            )
                        }

                    case .paragraph(let text, let isOpening):
                        let formattedParagraph = text.containsCJK ? "　　\(text)" : text
                        if isOpening {
                            HStack(alignment: .top, spacing: 12) {
                                RoundedRectangle(cornerRadius: 2, style: .continuous)
                                    .fill(
                                        LinearGradient(
                                            colors: [AppTheme.accent, AppTheme.accentLight.opacity(0.5)],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        )
                                    )
                                    .frame(width: 3.5)
                                    .padding(.vertical, 4)

                                Text(formattedParagraph)
                                    .font(.system(size: fontSettings.scaled(20.5), weight: .regular))
                                    .foregroundStyle(AppTheme.primaryText)
                                    .lineSpacing(9.5)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        } else {
                            Text(formattedParagraph)
                                .font(.system(size: fontSettings.scaled(20.5), weight: .regular))
                                .foregroundStyle(AppTheme.primaryText)
                                .lineSpacing(9.5)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }

                // 4. Warm Keepsake Colophon Footer
                VStack(spacing: 12) {
                    ornamentalDivider
                        .padding(.top, 4)

                    HStack(spacing: 8) {
                        Spacer()
                        Text(L("留住每一刻温暖光阴 · VoxFrame 珍藏", "Keeping every warm moment · VoxFrame"))
                            .font(.system(size: 13, weight: .medium, design: .rounded))
                            .foregroundStyle(AppTheme.secondaryText.opacity(0.85))
                            .multilineTextAlignment(.trailing)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(L("珍", "V"))
                            .font(.system(size: 11.5, weight: .bold, design: .serif))
                            .foregroundStyle(.white)
                            .frame(width: 21, height: 21)
                            .background(
                                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                                    .fill(AppTheme.accent.opacity(0.82))
                            )
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 24)
            .frame(width: cardWidth, alignment: .leading)
            .background(
                // Warm cream paper card with subtle double-frame border & corner ornaments
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(red: 1.0, green: 0.996, blue: 0.986),
                                Color(red: 0.992, green: 0.984, blue: 0.968)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .strokeBorder(Color(red: 0.84, green: 0.77, blue: 0.68).opacity(0.62), lineWidth: 1.1)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 19, style: .continuous)
                            .strokeBorder(Color(red: 0.84, green: 0.77, blue: 0.68).opacity(0.35), lineWidth: 0.7)
                            .padding(6)
                    )
                    .overlay(
                        KeepsakeCornerOrnaments()
                            .padding(12)
                    )
                    .shadow(color: Color(red: 0.38, green: 0.28, blue: 0.18).opacity(0.07), radius: 14, x: 0, y: 6)
            )
    }

    @ViewBuilder
    private func metadataTimeBadge(_ time: String) -> some View {
        if !time.isEmpty {
            HStack(spacing: 5) {
                Image(systemName: "calendar")
                    .font(.system(size: fontSettings.scaled(12.5, maxScale: 1.3), weight: .semibold))
                Text(time)
                    .font(.system(size: fontSettings.scaled(14, maxScale: 1.35), weight: .semibold))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(AppTheme.accent)
            .padding(.horizontal, 11)
            .padding(.vertical, 5)
            .background(AppTheme.accentSoftFill)
            .clipShape(Capsule())
            .overlay(
                Capsule().strokeBorder(AppTheme.accent.opacity(0.22), lineWidth: 0.8)
            )
        }
    }

    @ViewBuilder
    private func metadataLocationBadge(_ location: String) -> some View {
        if !location.isEmpty {
            HStack(spacing: 4) {
                Image(systemName: "mappin.and.ellipse")
                    .font(.system(size: fontSettings.scaled(12.5, maxScale: 1.3), weight: .semibold))
                Text(location)
                    .font(.system(size: fontSettings.scaled(14, maxScale: 1.35), weight: .medium))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(AppTheme.secondaryText)
            .padding(.horizontal, 11)
            .padding(.vertical, 5)
            .background(AppTheme.surfaceMuted.opacity(0.75))
            .clipShape(Capsule())
        }
    }

    // MARK: - Interleaving Layout Engine

    private enum DiaryBlock {
        case heroPhoto(Int)
        case interleavedPhoto(Int)
        case photoPair(Int, Int)
        case paragraph(String, isOpening: Bool)
    }

    private func buildInterleavedBlocks(paragraphs: [String], photos: [UIImage]) -> [DiaryBlock] {
        var result: [DiaryBlock] = []
        var nextPhotoIdx = 0

        // Hero photo at top if present
        if !photos.isEmpty {
            result.append(.heroPhoto(0))
            nextPhotoIdx = 1
        }

        // Weave remaining photos naturally between story paragraphs
        for (pIdx, text) in paragraphs.enumerated() {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            result.append(.paragraph(trimmed, isOpening: pIdx == 0))

            if (pIdx == 0 || pIdx == 2) && nextPhotoIdx < photos.count {
                result.append(.interleavedPhoto(nextPhotoIdx))
                nextPhotoIdx += 1
            }
        }

        // Any extra photos laid out as warm Polaroid pairs
        while nextPhotoIdx < photos.count {
            if nextPhotoIdx + 1 < photos.count {
                result.append(.photoPair(nextPhotoIdx, nextPhotoIdx + 1))
                nextPhotoIdx += 2
            } else {
                result.append(.interleavedPhoto(nextPhotoIdx))
                nextPhotoIdx += 1
            }
        }

        return result
    }

    // MARK: - Polaroid & Ornamental Components

    private var ornamentalDivider: some View {
        HStack(spacing: 10) {
            Rectangle()
                .fill(Color(red: 0.84, green: 0.77, blue: 0.68).opacity(0.6))
                .frame(height: 0.8)
            Image(systemName: "diamond.fill")
                .font(.system(size: 7))
                .foregroundStyle(AppTheme.accent.opacity(0.65))
            Rectangle()
                .fill(Color(red: 0.84, green: 0.77, blue: 0.68).opacity(0.6))
                .frame(height: 0.8)
        }
    }

    private func polaroidPhotoCard(
        image: UIImage,
        allPhotos: [UIImage],
        index: Int,
        width: CGFloat,
        maxHeight: CGFloat,
        tiltDegrees: Double
    ) -> some View {
        let matPadding: CGFloat = 9
        let innerPhotoWidth = max(width - matPadding * 2, 180)
        let aspect = image.size.width / max(image.size.height, 1)
        let naturalHeight = innerPhotoWidth / max(aspect, 0.35)
        let clampedHeight = min(max(naturalHeight, 190), maxHeight)

        return VStack(spacing: 0) {
            Color.clear
                .overlay(
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                )
                .clipped()
                .frame(width: innerPhotoWidth, height: clampedHeight)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

            HStack {
                Text(allPhotos.count > 1
                     ? L(
                        "珍藏影像 · \(String(format: "%02d", index + 1)) / \(String(format: "%02d", allPhotos.count))",
                        "Photo · \(String(format: "%02d", index + 1)) / \(String(format: "%02d", allPhotos.count))"
                     )
                     : L("珍藏影像", "Keepsake Photo"))
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(AppTheme.secondaryText.opacity(0.85))
                Spacer()
                HStack(spacing: 3) {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 10.5, weight: .medium))
                    Text(L("轻点放大", "Tap to zoom"))
                        .font(.system(size: 11.5))
                }
                .foregroundStyle(AppTheme.secondaryText.opacity(0.65))
            }
            .padding(.top, 9)
            .padding(.horizontal, 4)
        }
        .padding(.top, matPadding)
        .padding(.horizontal, matPadding)
        .padding(.bottom, 11)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color(red: 0.85, green: 0.79, blue: 0.72).opacity(0.65), lineWidth: 0.9)
        )
        .shadow(color: Color(red: 0.35, green: 0.26, blue: 0.16).opacity(0.10), radius: 10, x: 0, y: 4)
        .rotationEffect(.degrees(tiltDegrees))
        .contentShape(Rectangle())
        .onTapGesture {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) {
                zoomedPhotoPreview = DiaryPhotoPreview(images: allPhotos, initialIndex: index)
            }
        }
    }

    private func compactPolaroidTile(
        image: UIImage,
        allPhotos: [UIImage],
        index: Int,
        width: CGFloat,
        tiltDegrees: Double
    ) -> some View {
        let matPadding: CGFloat = 7
        let photoW = max(width - matPadding * 2, 100)
        let photoH = photoW * 0.92

        return VStack(spacing: 0) {
            Color.clear
                .overlay(
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                )
                .clipped()
                .frame(width: photoW, height: photoH)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

            HStack {
                Spacer()
                Text("\(String(format: "%02d", index + 1)) / \(String(format: "%02d", allPhotos.count))")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(AppTheme.secondaryText.opacity(0.75))
            }
            .padding(.top, 7)
            .padding(.horizontal, 2)
        }
        .padding(.top, matPadding)
        .padding(.horizontal, matPadding)
        .padding(.bottom, 8)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color(red: 0.85, green: 0.79, blue: 0.72).opacity(0.65), lineWidth: 0.8)
        )
        .shadow(color: Color(red: 0.35, green: 0.26, blue: 0.16).opacity(0.09), radius: 7, x: 0, y: 3)
        .rotationEffect(.degrees(tiltDegrees))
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
                Text(L("修改这篇日记", "Edit This Diary"))
                    .font(.system(size: fontSettings.scaled(18.5, maxScale: 1.4), weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.primaryText)
                    .fixedSize(horizontal: false, vertical: true)
                Text(L("说话或打字告诉我要改的地方，PDF 文档会自动同步更新", "Speak or type any edits — your PDF updates automatically"))
                    .font(.system(size: fontSettings.scaled(14, maxScale: 1.35)))
                    .foregroundStyle(AppTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !entry.revisionHistory.isEmpty {
                VStack(spacing: 10) {
                    ForEach(entry.revisionHistory) { msg in
                        if msg.role == .user {
                            HStack {
                                Spacer(minLength: 44)
                                Text(msg.text)
                                    .font(.system(size: fontSettings.scaled(16.5), weight: .medium))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 10)
                                    .background(AppTheme.accent)
                                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            }
                        } else {
                            HStack {
                                Text(msg.text)
                                    .font(.system(size: fontSettings.scaled(16.5)))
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
                    Text(L("正在为您修改日记...", "Updating your diary..."))
                        .font(.system(size: fontSettings.scaled(15.5, maxScale: 1.35), weight: .medium))
                        .foregroundStyle(AppTheme.secondaryText)
                }
                .padding(.vertical, 4)
            }

            VoiceCapableInputBar(
                text: $editInstruction,
                placeholderFocused: L("例如：把时间改成前年秋天、多写一点细节...", "e.g., Change date to Autumn 2022, add more details..."),
                placeholderIdle: L("按住说话，或点右侧免按畅聊修改", "Hold to speak, or tap Talk to edit"),
                isDisabled: appState.isRevisingDiary,
                showHandsFreeButton: true,
                captureOriginalAudio: false,
                onSubmit: { instruction, _ in
                    Task {
                        await appState.reviseDiary(diaryID: entry.id, instruction: instruction)
                    }
                },
                onVoiceTranscriptReady: { transcript in
                    appState.presentVoiceReview(
                        transcript: transcript,
                        confirmButtonTitle: L("确认修改", "Apply Edit"),
                        customContext: L(
                            "当前正在修改日记《\(entry.title)》，拍摄时间：\(entry.shootingTime)，地点：\(entry.location)。",
                            "Editing diary \"\(entry.title)\", Date: \(entry.shootingTime), Location: \(entry.location)."
                        )
                    ) { confirmedInstruction, _ in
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
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(AppTheme.cardSurface)
                .overlay(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .strokeBorder(AppTheme.cardBorder, lineWidth: 1)
                )
        )
    }

    private func exportWeChatVideo(entry: DiaryEntry, photos: [UIImage]) {
        guard !isExportingVideo else { return }
        withAnimation(.easeInOut(duration: 0.2)) {
            isExportingVideo = true
            videoExportProgress = 0.05
            videoExportStatus = L("正在准备声音与大字字幕...", "Preparing audio & subtitles...")
        }
        let author = appState.userProfile.displayName

        Task {
            do {
                let videoURL = try await MemoirVideoGenerator.generateVideoPostcard(
                    entry: entry,
                    photos: photos,
                    authorName: author
                ) { progress, status in
                    Task { @MainActor in
                        self.videoExportProgress = progress
                        self.videoExportStatus = status
                    }
                }
                await MainActor.run {
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    withAnimation(.easeInOut(duration: 0.2)) {
                        isExportingVideo = false
                    }
                    sharedVideoItem = ShareableFileItem(url: videoURL)
                }
            } catch {
                await MainActor.run {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        isExportingVideo = false
                    }
                    let msg = (error as? LocalizedError)?.errorDescription ?? L("合成视频稍微卡了一下，请再点一次试试哦", "Video creation hit a snag. Please tap again to retry.")
                    showToast(msg)
                }
            }
        }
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

// MARK: - Delicate L-Shaped Corner Ornaments for Keepsake Paper

private struct KeepsakeCornerOrnaments: View {
    private let arm: CGFloat = 14

    var body: some View {
        GeometryReader { geo in
            Path { path in
                let w = geo.size.width
                let h = geo.size.height

                // Top-left
                path.move(to: CGPoint(x: 0, y: arm))
                path.addLine(to: CGPoint(x: 0, y: 0))
                path.addLine(to: CGPoint(x: arm, y: 0))

                // Top-right
                path.move(to: CGPoint(x: w - arm, y: 0))
                path.addLine(to: CGPoint(x: w, y: 0))
                path.addLine(to: CGPoint(x: w, y: arm))

                // Bottom-left
                path.move(to: CGPoint(x: 0, y: h - arm))
                path.addLine(to: CGPoint(x: 0, y: h))
                path.addLine(to: CGPoint(x: arm, y: h))

                // Bottom-right
                path.move(to: CGPoint(x: w - arm, y: h))
                path.addLine(to: CGPoint(x: w, y: h))
                path.addLine(to: CGPoint(x: w, y: h - arm))
            }
            .stroke(
                AppTheme.accent.opacity(0.42),
                style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round)
            )
        }
        .allowsHitTesting(false)
    }
}
