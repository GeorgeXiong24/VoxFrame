import SwiftUI

struct DiaryView: View {
    @Bindable var appState: AppState

    /// Remembers whether user entered directly into a single diary (e.g. from Chat button)
    /// so Back returns cleanly to Chat.
    @State private var openedDirectlyToDetail: Bool = false
    @State private var isClosingOverview: Bool = false
    @State private var isDetailPhotoPreviewOpen: Bool = false
    @State private var sortOption: DiarySortOption = .createdNewest
    @State private var selectedPersonFilter: String? = nil
    @State private var showMemoirBookSheet: Bool = false
    @State private var pendingDeleteDiary: DiaryEntry? = nil
    @State private var sharedFileItem: ShareableFileItem? = nil

    private var sortedDiaries: [DiaryEntry] {
        let filtered: [DiaryEntry] = {
            guard let person = selectedPersonFilter else { return appState.diaries }
            return appState.diaries.filter { $0.peopleTags.contains(person) }
        }()
        switch sortOption {
        case .createdNewest:
            return filtered.sorted { $0.createdAt > $1.createdAt }
        case .createdOldest:
            return filtered.sorted { $0.createdAt < $1.createdAt }
        case .memoryNewest:
            return filtered.sorted {
                if $0.resolvedMemoryDate == $1.resolvedMemoryDate {
                    return $0.createdAt > $1.createdAt
                }
                return $0.resolvedMemoryDate > $1.resolvedMemoryDate
            }
        case .memoryOldest:
            return filtered.sorted {
                if $0.resolvedMemoryDate == $1.resolvedMemoryDate {
                    return $0.createdAt < $1.createdAt
                }
                return $0.resolvedMemoryDate < $1.resolvedMemoryDate
            }
        }
    }

    var body: some View {
        ZStack {
            // Base layer: Keep Diary Overview mounted behind Detail View (when entered via list)
            // so swiping back from DiaryDetailView peels smoothly onto Diary Overview with ZERO flash of Chat History!
            if !openedDirectlyToDetail || appState.activeDiaryID == nil {
                DiaryOverviewLayer(
                    appState: appState,
                    diaries: sortedDiaries,
                    sortOption: $sortOption,
                    selectedPersonFilter: $selectedPersonFilter,
                    isClosingOverview: $isClosingOverview,
                    onSelectDiary: { entryID in
                        guard !isClosingOverview else { return }
                        openedDirectlyToDetail = false
                        withAnimation(.spring(response: 0.36, dampingFraction: 0.88)) {
                            appState.activeDiaryID = entryID
                        }
                    },
                    onShareDiary: { entry in
                        if let url = appState.ensurePDFURL(for: entry.id) {
                            sharedFileItem = ShareableFileItem(url: url)
                        }
                    },
                    onOpenMemoirBookExport: {
                        showMemoirBookSheet = true
                    },
                    onRequestDelete: { entry in
                        pendingDeleteDiary = entry
                    },
                    onCloseOverview: {
                        isClosingOverview = true
                        TextToSpeechService.shared.stop()
                        withAnimation(.spring(response: 0.36, dampingFraction: 0.88)) {
                            appState.showDiaryView = false
                        }
                    }
                )
                .interactiveEdgeDismiss(isEnabled: appState.activeDiaryID == nil) {
                    isClosingOverview = true
                    TextToSpeechService.shared.stop()
                    appState.showDiaryView = false
                    appState.activeDiaryID = nil
                }
                .zIndex(1)
            }

            // Detail layer slides independently on top of Diary Overview (or directly over Chat)
            if let activeID = appState.activeDiaryID {
                DiaryDetailView(
                    appState: appState,
                    diaryID: activeID,
                    onPhotoPreviewChanged: { isOpen in
                        isDetailPhotoPreviewOpen = isOpen
                    }
                ) {
                    closeActiveDetail(animated: true)
                }
                .interactiveEdgeDismiss(isEnabled: !isDetailPhotoPreviewOpen) {
                    closeActiveDetail(animated: false)
                }
                .transition(.move(edge: .trailing))
                .zIndex(10)
            }
        }
        .onAppear {
            UIApplication.dismissKeyboard()
            openedDirectlyToDetail = (appState.activeDiaryID != nil)
            isClosingOverview = false
        }
        .sheet(item: $sharedFileItem) { item in
            ShareSheetView(items: [item.url])
        }
        .sheet(isPresented: $showMemoirBookSheet) {
            MemoirBookExportSheetView(appState: appState)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .alert(L("删除日记", "Delete Diary"), isPresented: Binding(
            get: { pendingDeleteDiary != nil },
            set: { if !$0 { pendingDeleteDiary = nil } }
        )) {
            Button(L("取消", "Cancel"), role: .cancel) {
                pendingDeleteDiary = nil
            }
            Button(L("删除", "Delete"), role: .destructive) {
                if let entry = pendingDeleteDiary {
                    appState.deleteDiary(id: entry.id)
                }
                pendingDeleteDiary = nil
            }
        } message: {
            Text(L(
                "确定要删除日记《\(pendingDeleteDiary?.displayShortTitle ?? "")》吗？删除后无法恢复。",
                "Delete \"\(pendingDeleteDiary?.displayShortTitle ?? "")\"? This action cannot be undone."
            ))
        }
    }

    private func closeActiveDetail(animated: Bool) {
        isDetailPhotoPreviewOpen = false
        TextToSpeechService.shared.stop()
        if openedDirectlyToDetail {
            if animated {
                withAnimation(.spring(response: 0.36, dampingFraction: 0.88)) {
                    appState.showDiaryView = false
                    appState.activeDiaryID = nil
                }
            } else {
                appState.showDiaryView = false
                appState.activeDiaryID = nil
            }
        } else {
            if animated {
                withAnimation(.spring(response: 0.34, dampingFraction: 0.88)) {
                    appState.activeDiaryID = nil
                }
            } else {
                appState.activeDiaryID = nil
            }
        }
    }
}

// MARK: - Diary Overview Layer (Reads `isSwipeDismissActive` so swiping back NEVER triggers a card tap)

private struct DiaryOverviewLayer: View {
    @Bindable var appState: AppState
    let diaries: [DiaryEntry]
    @Binding var sortOption: DiarySortOption
    @Binding var selectedPersonFilter: String?
    @Binding var isClosingOverview: Bool
    let onSelectDiary: (UUID) -> Void
    let onShareDiary: (DiaryEntry) -> Void
    let onOpenMemoirBookExport: () -> Void
    let onRequestDelete: (DiaryEntry) -> Void
    let onCloseOverview: () -> Void

    @Environment(\.isSwipeDismissActive) private var isSwipeDismissActive
    private var fontSettings: AppFontSettings { AppFontSettings.shared }

    private static let createdShortFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "M/d"
        return f
    }()

    var body: some View {
        ZStack {
            // Full-bleed edge-to-edge warm paper background covering top status bar & bottom home indicator
            AppTheme.background
                .ignoresSafeArea()

            GeometryReader { geo in
                let viewportWidth = geo.size.width

                VStack(spacing: 0) {
                    // Clean Navigation Bar with Left Return + Right Sort Menu
                    HStack(spacing: 8) {
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            onCloseOverview()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "chevron.left")
                                    .font(.system(size: fontSettings.scaled(16, maxScale: 1.2), weight: .semibold))
                                Text(L("返回", "Back"))
                                    .font(.system(size: fontSettings.scaled(16.5, maxScale: 1.2), weight: .semibold))
                                    .lineLimit(1)
                            }
                            .foregroundStyle(AppTheme.primaryText)
                            .padding(.horizontal, 13)
                            .frame(height: 44)
                            .background(AppTheme.cardSurface)
                            .clipShape(Capsule())
                            .overlay(
                                Capsule().strokeBorder(AppTheme.cardBorder, lineWidth: 1)
                            )
                        }
                        .buttonStyle(ScalePressButtonStyle())
                        .fixedSize(horizontal: true, vertical: false)

                        Spacer(minLength: 4)

                        Text(L("我的日记", "My Diaries"))
                            .font(.system(size: fontSettings.scaled(20, maxScale: 1.25), weight: .bold, design: .rounded))
                            .foregroundStyle(AppTheme.primaryText)
                            .lineLimit(1)
                            .minimumScaleFactor(0.78)

                        Spacer(minLength: 4)

                        // Item 5: Sort Menu (记录时间 vs 回忆时间)
                        Menu {
                            Section(L("按记录时间排序", "Sort by Date Saved")) {
                                sortMenuButton(.createdNewest)
                                sortMenuButton(.createdOldest)
                            }
                            Section(L("按回忆时间排序", "Sort by Memory Date")) {
                                sortMenuButton(.memoryNewest)
                                sortMenuButton(.memoryOldest)
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.up.arrow.down")
                                    .font(.system(size: fontSettings.scaled(13.5, maxScale: 1.2), weight: .semibold))
                                Text(sortOption.shortLabel)
                                    .font(.system(size: fontSettings.scaled(14.5, maxScale: 1.2), weight: .semibold))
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
                        .fixedSize(horizontal: true, vertical: false)
                        .accessibilityLabel(L("日记排序方式", "Sort diaries"))
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                    .padding(.bottom, 10)
                    .frame(width: viewportWidth)

                    // Horizontal "按亲友筛选" Pill Bar (appears whenever diaries carry tagged/remembered relatives)
                    if !appState.allDiaryPeopleTags.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                personFilterPill(title: L("全部", "All"), person: nil)
                                ForEach(appState.allDiaryPeopleTags, id: \.self) { person in
                                    personFilterPill(title: person, person: person)
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 4)
                        }
                        .frame(width: viewportWidth)
                        .padding(.bottom, 8)
                    }

                    if appState.diaries.isEmpty {
                        Spacer()

                        VStack(spacing: 18) {
                            ZStack {
                                Circle()
                                    .fill(AppTheme.surfaceMuted)
                                    .frame(width: 88, height: 88)
                                Image(systemName: "book.pages")
                                    .font(.system(size: 36, weight: .medium))
                                    .foregroundStyle(AppTheme.accent)
                            }

                            Text(L("还没有日记", "No Diaries Yet"))
                                .font(.system(size: fontSettings.scaled(23, maxScale: 1.35), weight: .bold, design: .rounded))
                                .foregroundStyle(AppTheme.primaryText)
                                .multilineTextAlignment(.center)

                            Text(L(
                                "和照片聊完故事后，整理好的回忆都会收藏在这里。",
                                "After chatting about your photos, your finished memoir stories will be kept right here."
                            ))
                                .font(.system(size: fontSettings.scaled(17, maxScale: 1.35)))
                                .foregroundStyle(AppTheme.secondaryText)
                                .multilineTextAlignment(.center)
                                .lineSpacing(5)
                                .padding(.horizontal, 40)
                        }
                        .frame(width: viewportWidth)

                        Spacer()
                    } else {
                        // Strictly pin ScrollView content to `viewportWidth` so large fonts can NEVER push cards off the right edge
                        ScrollView(.vertical, showsIndicators: false) {
                            VStack(spacing: 12) {
                                // Keepsake Book Compiler Banner ("编撰整本《岁月传家册》")
                                Button {
                                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                    onOpenMemoirBookExport()
                                } label: {
                                    HStack(spacing: 12) {
                                        ZStack {
                                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                .fill(AppTheme.accentGradient)
                                                .frame(width: 44, height: 44)
                                            Image(systemName: "books.vertical.fill")
                                                .font(.system(size: 19, weight: .semibold))
                                                .foregroundStyle(.white)
                                        }

                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(L("编撰整本《岁月传家纪念册》", "Compile Keepsake Memoir Book"))
                                                .font(.system(size: fontSettings.scaled(16.5), weight: .bold, design: .rounded))
                                                .foregroundStyle(AppTheme.primaryText)
                                                .multilineTextAlignment(.leading)
                                                .fixedSize(horizontal: false, vertical: true)
                                            Text(L(
                                                "按年代分章排封面目录，一键导出可打印装订 PDF",
                                                "Chapters by era with cover & contents · Export print-ready PDF"
                                            ))
                                                .font(.system(size: fontSettings.scaled(13, maxScale: 1.35)))
                                                .foregroundStyle(AppTheme.secondaryText)
                                                .multilineTextAlignment(.leading)
                                                .fixedSize(horizontal: false, vertical: true)
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)

                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 14, weight: .bold))
                                            .foregroundStyle(AppTheme.accent)
                                    }
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 12)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(Color(red: 0.996, green: 0.968, blue: 0.938))
                                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                                            .strokeBorder(AppTheme.accent.opacity(0.28), lineWidth: 1)
                                    )
                                }
                                .buttonStyle(ScalePressButtonStyle())

                                if diaries.isEmpty {
                                    Text(L(
                                        "暂时没有找到关于「\(selectedPersonFilter ?? "")」的日记",
                                        "No diaries found featuring \"\(selectedPersonFilter ?? "")\" yet"
                                    ))
                                        .font(.system(size: fontSettings.scaled(16, maxScale: 1.35)))
                                        .foregroundStyle(AppTheme.secondaryText)
                                        .multilineTextAlignment(.center)
                                        .padding(.vertical, 40)
                                } else {
                                    ForEach(diaries) { entry in
                                        compactDiaryCard(entry)
                                    }
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.top, 4)
                            .padding(.bottom, 48)
                            .frame(width: viewportWidth, alignment: .leading)
                        }
                        .frame(width: viewportWidth)
                        .clipped()
                    }
                }
                .frame(width: viewportWidth, height: geo.size.height)
            }
            .ignoresSafeArea(.container, edges: .bottom)
        }
    }

    private func personFilterPill(title: String, person: String?) -> some View {
        let isSelected = selectedPersonFilter == person
        return Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            withAnimation(.spring(response: 0.30, dampingFraction: 0.86)) {
                selectedPersonFilter = person
            }
        } label: {
            HStack(spacing: 4) {
                if person != nil {
                    Image(systemName: "person.fill")
                        .font(.system(size: 11.5, weight: .semibold))
                }
                Text(title)
                    .font(.system(size: 14.5, weight: isSelected ? .bold : .medium, design: .rounded))
            }
            .foregroundStyle(isSelected ? .white : AppTheme.primaryText)
            .padding(.horizontal, 13)
            .padding(.vertical, 7)
            .background(isSelected ? AppTheme.accent : AppTheme.cardSurface)
            .clipShape(Capsule())
            .overlay(
                Capsule().strokeBorder(isSelected ? Color.clear : AppTheme.cardBorder, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private func sortMenuButton(_ option: DiarySortOption) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
                sortOption = option
            }
        } label: {
            if sortOption == option {
                Label(option.displayTitle, systemImage: "checkmark")
            } else {
                Text(option.displayTitle)
            }
        }
    }

    // MARK: - Compact Editorial Diary Card (Item 4: Short title without time + compact height)

    private func compactDiaryCard(_ entry: DiaryEntry) -> some View {
        let coverImage = entry.photoFilenames.first.flatMap { LocalMemoirStore.loadPhoto(filename: $0) }
        let cardShape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        let isLargeFont = fontSettings.scale >= 1.20
        let compactLoc = entry.displayCompactLocation

        return HStack(alignment: isLargeFont ? .top : .center, spacing: 12) {
            if let coverImage {
                Color.clear
                    .overlay(
                        Image(uiImage: coverImage)
                            .resizable()
                            .scaledToFill()
                    )
                    .clipped()
                    .frame(width: isLargeFont ? 72 : 82, height: isLargeFont ? 72 : 82)
                    .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .strokeBorder(AppTheme.subtleBorder, lineWidth: 0.8)
                    )
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .center, spacing: 6) {
                    Text(entry.displayShortTitle)
                        .font(.system(size: fontSettings.scaled(19), weight: .bold, design: .rounded))
                        .foregroundStyle(AppTheme.primaryText)
                        .lineLimit(isLargeFont ? 2 : 1)
                        .fixedSize(horizontal: false, vertical: true)

                    if !entry.availableVoiceClips.isEmpty {
                        HStack(spacing: 2) {
                            Image(systemName: "waveform")
                                .font(.system(size: 10, weight: .bold))
                            Text(L("原声", "Voice"))
                                .font(.system(size: 11, weight: .bold))
                        }
                        .foregroundStyle(AppTheme.accent)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(AppTheme.accentSoftFill)
                        .clipShape(Capsule())
                        .fixedSize()
                    }
                }

                // Concise memory time + condensed location: stacks into 2 lines at large font so nothing EVER overflows horizontally
                if isLargeFont && !compactLoc.isEmpty {
                    VStack(alignment: .leading, spacing: 3) {
                        diaryCardTimeLabel(entry)
                        diaryCardLocationLabel(compactLoc)
                    }
                } else {
                    HStack(spacing: 6) {
                        diaryCardTimeLabel(entry)
                            .layoutPriority(2)

                        if !compactLoc.isEmpty {
                            Text("·")
                                .foregroundStyle(AppTheme.secondaryText.opacity(0.6))
                            diaryCardLocationLabel(compactLoc)
                                .layoutPriority(1)
                        }
                    }
                }

                if let firstPara = entry.paragraphs.first {
                    Text(firstPara)
                        .font(.system(size: fontSettings.scaled(15)))
                        .foregroundStyle(AppTheme.secondaryText)
                        .lineLimit(isLargeFont ? 2 : 1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Image(systemName: "chevron.right")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(AppTheme.secondaryText.opacity(0.5))
                .padding(.top, isLargeFont ? 4 : 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardShape.fill(AppTheme.cardSurface))
        .overlay(cardShape.strokeBorder(AppTheme.cardBorder, lineWidth: 1))
        .clipShape(cardShape)
        .shadow(color: Color.black.opacity(0.035), radius: 6, x: 0, y: 2)
        .contentShape(cardShape)
        .contentShape(.contextMenuPreview, cardShape)
        .onTapGesture {
            guard !isSwipeDismissActive && !isClosingOverview else { return }
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            onSelectDiary(entry.id)
        }
        .contextMenu {
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                onShareDiary(entry)
            } label: {
                Label(L("转发分享日记", "Share Diary PDF"), systemImage: "square.and.arrow.up")
            }

            Button(role: .destructive) {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                onRequestDelete(entry)
            } label: {
                Label(L("删除这篇日记", "Delete Diary"), systemImage: "trash")
            }
        }
    }

    @ViewBuilder
    private func diaryCardTimeLabel(_ entry: DiaryEntry) -> some View {
        if !entry.shootingTime.isEmpty {
            HStack(spacing: 3) {
                Image(systemName: "calendar")
                    .font(.system(size: fontSettings.scaled(12, maxScale: 1.35), weight: .semibold))
                Text(entry.shootingTime)
                    .font(.system(size: fontSettings.scaled(13.5, maxScale: 1.45), weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .foregroundStyle(AppTheme.accent)
        } else {
            HStack(spacing: 3) {
                Image(systemName: "clock")
                    .font(.system(size: fontSettings.scaled(12, maxScale: 1.35), weight: .medium))
                Text(L(
                    "记录于 \(Self.createdShortFormatter.string(from: entry.createdAt))",
                    "Saved \(Self.createdShortFormatter.string(from: entry.createdAt))"
                ))
                    .font(.system(size: fontSettings.scaled(13.5, maxScale: 1.45), weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .foregroundStyle(AppTheme.secondaryText)
        }
    }

    private func diaryCardLocationLabel(_ compactLoc: String) -> some View {
        HStack(spacing: 2) {
            Image(systemName: "mappin.and.ellipse")
                .font(.system(size: fontSettings.scaled(11.5, maxScale: 1.35), weight: .medium))
            Text(compactLoc)
                .font(.system(size: fontSettings.scaled(13.5, maxScale: 1.45)))
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .foregroundStyle(AppTheme.secondaryText)
    }
}
