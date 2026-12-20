import SwiftUI

struct DiaryView: View {
    @Bindable var appState: AppState

    /// Remembers whether user entered directly into a single diary (e.g. from Chat button)
    /// so Back returns cleanly to Chat.
    @State private var openedDirectlyToDetail: Bool = false
    @State private var isClosingOverview: Bool = false
    @State private var isDetailPhotoPreviewOpen: Bool = false
    @State private var sortOption: DiarySortOption = .createdNewest
    @State private var pendingDeleteDiary: DiaryEntry? = nil
    @State private var sharedFileItem: ShareableFileItem? = nil

    private var sortedDiaries: [DiaryEntry] {
        switch sortOption {
        case .createdNewest:
            return appState.diaries.sorted { $0.createdAt > $1.createdAt }
        case .createdOldest:
            return appState.diaries.sorted { $0.createdAt < $1.createdAt }
        case .memoryNewest:
            return appState.diaries.sorted {
                if $0.resolvedMemoryDate == $1.resolvedMemoryDate {
                    return $0.createdAt > $1.createdAt
                }
                return $0.resolvedMemoryDate > $1.resolvedMemoryDate
            }
        case .memoryOldest:
            return appState.diaries.sorted {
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
        .alert("删除日记", isPresented: Binding(
            get: { pendingDeleteDiary != nil },
            set: { if !$0 { pendingDeleteDiary = nil } }
        )) {
            Button("取消", role: .cancel) {
                pendingDeleteDiary = nil
            }
            Button("删除", role: .destructive) {
                if let entry = pendingDeleteDiary {
                    appState.deleteDiary(id: entry.id)
                }
                pendingDeleteDiary = nil
            }
        } message: {
            Text("确定要删除日记《\(pendingDeleteDiary?.displayShortTitle ?? "")》吗？删除后无法恢复。")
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
    @Binding var isClosingOverview: Bool
    let onSelectDiary: (UUID) -> Void
    let onShareDiary: (DiaryEntry) -> Void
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
            AppTheme.background
                .ignoresSafeArea()

            VStack(spacing: 0) {
                // Clean Navigation Bar with Left Return + Right Sort Menu
                HStack(spacing: 10) {
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        onCloseOverview()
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

                    Text("我的日记")
                        .font(.system(size: 21, weight: .bold, design: .rounded))
                        .foregroundStyle(AppTheme.primaryText)

                    Spacer()

                    // Item 5: Sort Menu (记录时间 vs 回忆时间)
                    Menu {
                        Section("按记录时间排序") {
                            sortMenuButton(.createdNewest)
                            sortMenuButton(.createdOldest)
                        }
                        Section("按回忆时间排序") {
                            sortMenuButton(.memoryNewest)
                            sortMenuButton(.memoryOldest)
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "arrow.up.arrow.down")
                                .font(.system(size: 14, weight: .semibold))
                            Text(sortOption.shortLabel)
                                .font(.system(size: 15, weight: .semibold))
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
                    .accessibilityLabel("日记排序方式")
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 12)

                if diaries.isEmpty {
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

                        Text("还没有日记")
                            .font(.system(size: 23, weight: .bold, design: .rounded))
                            .foregroundStyle(AppTheme.primaryText)

                        Text("和照片聊完故事后，整理好的回忆都会收藏在这里。")
                            .font(.system(size: 17))
                            .foregroundStyle(AppTheme.secondaryText)
                            .multilineTextAlignment(.center)
                            .lineSpacing(5)
                            .padding(.horizontal, 40)
                    }

                    Spacer()
                } else {
                    // Use VStack so contextMenu lift/dismiss is completely smooth without LazyVStack glitches
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 12) {
                            ForEach(diaries) { entry in
                                compactDiaryCard(entry)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 4)
                        .padding(.bottom, 32)
                    }
                }
            }
        }
    }

    private func sortMenuButton(_ option: DiarySortOption) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            withAnimation(.spring(response: 0.34, dampingFraction: 0.86)) {
                sortOption = option
            }
        } label: {
            if sortOption == option {
                Label(option.rawValue, systemImage: "checkmark")
            } else {
                Text(option.rawValue)
            }
        }
    }

    // MARK: - Compact Editorial Diary Card (Item 4: Short title without time + compact height)

    private func compactDiaryCard(_ entry: DiaryEntry) -> some View {
        let coverImage = entry.photoFilenames.first.flatMap { LocalMemoirStore.loadPhoto(filename: $0) }
        let cardShape = RoundedRectangle(cornerRadius: 18, style: .continuous)

        return HStack(alignment: .center, spacing: 14) {
            if let coverImage {
                Color.clear
                    .overlay(
                        Image(uiImage: coverImage)
                            .resizable()
                            .scaledToFill()
                    )
                    .clipped()
                    .frame(width: 82, height: 82)
                    .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .strokeBorder(AppTheme.subtleBorder, lineWidth: 0.8)
                    )
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(entry.displayShortTitle)
                    .font(.system(size: fontSettings.scaled(19), weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.primaryText)
                    .lineLimit(1)

                // Concise memory time + condensed location row (time prioritized so it is never cut off)
                HStack(spacing: 6) {
                    if !entry.shootingTime.isEmpty {
                        HStack(spacing: 3) {
                            Image(systemName: "calendar")
                                .font(.system(size: fontSettings.scaled(12), weight: .semibold))
                            Text(entry.shootingTime)
                                .font(.system(size: fontSettings.scaled(13.5), weight: .medium))
                                .lineLimit(1)
                        }
                        .foregroundStyle(AppTheme.accent)
                        .fixedSize(horizontal: true, vertical: false)
                        .layoutPriority(2)
                    } else {
                        HStack(spacing: 3) {
                            Image(systemName: "clock")
                                .font(.system(size: fontSettings.scaled(12), weight: .medium))
                            Text("记录于 \(Self.createdShortFormatter.string(from: entry.createdAt))")
                                .font(.system(size: fontSettings.scaled(13.5), weight: .medium))
                                .lineLimit(1)
                        }
                        .foregroundStyle(AppTheme.secondaryText)
                        .fixedSize(horizontal: true, vertical: false)
                        .layoutPriority(2)
                    }

                    let compactLoc = entry.displayCompactLocation
                    if !compactLoc.isEmpty {
                        Text("·")
                            .foregroundStyle(AppTheme.secondaryText.opacity(0.6))
                        HStack(spacing: 2) {
                            Image(systemName: "mappin.and.ellipse")
                                .font(.system(size: fontSettings.scaled(11.5), weight: .medium))
                            Text(compactLoc)
                                .font(.system(size: fontSettings.scaled(13.5)))
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                        .foregroundStyle(AppTheme.secondaryText)
                        .layoutPriority(1)
                    }
                }

                if let firstPara = entry.paragraphs.first {
                    Text(firstPara)
                        .font(.system(size: fontSettings.scaled(15)))
                        .foregroundStyle(AppTheme.secondaryText)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Image(systemName: "chevron.right")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(AppTheme.secondaryText.opacity(0.5))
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
                Label("转发分享日记", systemImage: "square.and.arrow.up")
            }

            Button(role: .destructive) {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                onRequestDelete(entry)
            } label: {
                Label("删除这篇日记", systemImage: "trash")
            }
        }
    }
}
