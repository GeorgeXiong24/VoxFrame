import SwiftUI

/// Warm, effortless sheet allowing elders (or children visiting them) to compile multiple diaries
/// into a single printable keepsake book PDF ("《岁月传家纪念册》") with cover, foreword & chapter TOC.
struct MemoirBookExportSheetView: View {
    @Bindable var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var bookTitle: String = ""
    @State private var selectedPersonFilter: String? = nil
    @State private var useAIForeword: Bool = true
    @State private var isGenerating: Bool = false
    @State private var statusText: String = "正在编排封面、目录与年代篇章..."
    @State private var generatedBookItem: ShareableFileItem? = nil
    @State private var errorMessage: String? = nil

    private var eligibleDiaries: [DiaryEntry] {
        guard let person = selectedPersonFilter else { return appState.diaries }
        return appState.diaries.filter { $0.peopleTags.contains(person) }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                AppTheme.background.ignoresSafeArea()

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 18) {
                        // Visual Book Cover Preview Card
                        VStack(spacing: 12) {
                            Text("✦  私家珍藏 · 岁月传家册  ✦")
                                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                                .tracking(1.4)
                                .foregroundStyle(AppTheme.accent)

                            Text(bookTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                 ? "\(appState.userProfile.displayName)的岁月回忆录"
                                 : bookTitle)
                                .font(.system(size: 24, weight: .bold, design: .rounded))
                                .foregroundStyle(AppTheme.primaryText)
                                .multilineTextAlignment(.center)

                            Text("收录 \(eligibleDiaries.count) 篇回忆 · 自动按年代分章排目录 · A4 打印直出")
                                .font(.system(size: 14))
                                .foregroundStyle(AppTheme.secondaryText)
                                .multilineTextAlignment(.center)
                        }
                        .padding(.vertical, 22)
                        .padding(.horizontal, 18)
                        .frame(maxWidth: .infinity)
                        .background(
                            LinearGradient(
                                colors: [
                                    Color(red: 1.0, green: 0.996, blue: 0.986),
                                    Color(red: 0.992, green: 0.976, blue: 0.955)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 22, style: .continuous)
                                .strokeBorder(AppTheme.accent.opacity(0.30), lineWidth: 1.2)
                        )

                        // Book Title Input
                        VStack(alignment: .leading, spacing: 8) {
                            Text("纪念册书名")
                                .font(.system(size: 17, weight: .bold, design: .rounded))
                                .foregroundStyle(AppTheme.primaryText)

                            TextField("输入书名", text: $bookTitle)
                                .font(.system(size: 18.5, weight: .medium))
                                .foregroundStyle(AppTheme.primaryText)
                                .padding(.horizontal, 14)
                                .frame(height: 50)
                                .background(AppTheme.cardSurface)
                                .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                                        .strokeBorder(AppTheme.cardBorder, lineWidth: 1)
                                )
                        }

                        // Optional Filter by Relative
                        if !appState.allDiaryPeopleTags.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("收录范围")
                                    .font(.system(size: 17, weight: .bold, design: .rounded))
                                    .foregroundStyle(AppTheme.primaryText)

                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 8) {
                                        filterChip(title: "全部日记 (\(appState.diaries.count)篇)", value: nil)
                                        ForEach(appState.allDiaryPeopleTags, id: \.self) { person in
                                            let cnt = appState.diaries.filter { $0.peopleTags.contains(person) }.count
                                            filterChip(title: "关于\(person) (\(cnt)篇)", value: person)
                                        }
                                    }
                                }
                            }
                        }

                        // Warm Foreword Toggle
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("自动撰写温暖卷首序言")
                                    .font(.system(size: 17, weight: .bold, design: .rounded))
                                    .foregroundStyle(AppTheme.primaryText)
                                Text("在扉页生成一段百字暖心寄语（无网络时自动采用经典序言）")
                                    .font(.system(size: 13.5))
                                    .foregroundStyle(AppTheme.secondaryText)
                            }

                            Spacer()

                            Toggle("", isOn: $useAIForeword)
                                .labelsHidden()
                                .tint(AppTheme.accent)
                        }
                        .padding(16)
                        .background(AppTheme.cardSurface)
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .strokeBorder(AppTheme.cardBorder, lineWidth: 1)
                        )

                        if let err = errorMessage {
                            Text(err)
                                .font(.system(size: 14.5, weight: .medium))
                                .foregroundStyle(Color(red: 0.80, green: 0.18, blue: 0.18))
                        }

                        // Generate CTA Button
                        Button {
                            generateBook()
                        } label: {
                            HStack(spacing: 10) {
                                if isGenerating {
                                    ProgressView()
                                        .tint(.white)
                                    Text(statusText)
                                        .font(.system(size: 17.5, weight: .bold))
                                } else {
                                    Image(systemName: "book.closed.fill")
                                        .font(.system(size: 19, weight: .semibold))
                                    Text("生成整本传家纪念册 PDF")
                                        .font(.system(size: 18.5, weight: .bold, design: .rounded))
                                }
                            }
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 58)
                            .background(AppTheme.accentGradient)
                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .shadow(color: AppTheme.accent.opacity(0.28), radius: 12, y: 5)
                        }
                        .buttonStyle(ScalePressButtonStyle())
                        .disabled(isGenerating || eligibleDiaries.isEmpty)
                        .opacity(eligibleDiaries.isEmpty ? 0.5 : 1.0)
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 14)
                    .padding(.bottom, 32)
                }
            }
            .navigationTitle("编撰传家纪念册")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(AppTheme.accent)
                }
            }
        }
        .onAppear {
            if bookTitle.isEmpty {
                bookTitle = "\(appState.userProfile.displayName)的岁月回忆录"
            }
        }
        .sheet(item: $generatedBookItem) { item in
            ShareSheetView(items: [item.url])
        }
    }

    private func filterChip(title: String, value: String?) -> some View {
        let isSelected = selectedPersonFilter == value
        return Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            selectedPersonFilter = value
            if let value {
                bookTitle = "和\(value)的温暖光阴"
            } else {
                bookTitle = "\(appState.userProfile.displayName)的岁月回忆录"
            }
        } label: {
            Text(title)
                .font(.system(size: 15, weight: isSelected ? .bold : .medium, design: .rounded))
                .foregroundStyle(isSelected ? .white : AppTheme.primaryText)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(isSelected ? AppTheme.accent : AppTheme.cardSurface)
                .clipShape(Capsule())
                .overlay(
                    Capsule().strokeBorder(isSelected ? Color.clear : AppTheme.cardBorder, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
    }

    private func generateBook() {
        let targetEntries = eligibleDiaries
        guard !targetEntries.isEmpty else { return }

        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        UIApplication.dismissKeyboard()
        isGenerating = true
        errorMessage = nil
        statusText = useAIForeword ? "正在撰写卷首序言..." : "正在排版封面、目录与年代篇章..."

        let finalTitle = bookTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "\(appState.userProfile.displayName)的岁月回忆录"
            : bookTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let author = appState.userProfile.displayName

        Task {
            var forewordText = MemoirBookPDFGenerator.defaultForeword(userName: author, diaryCount: targetEntries.count)
            if useAIForeword {
                let summaries = targetEntries.map {
                    let meta = [$0.shootingTime, $0.location].filter { !$0.isEmpty }.joined(separator: "·")
                    return meta.isEmpty ? $0.title : "\($0.title)（\(meta)）"
                }
                if let aiForeword = try? await CommandCodeAIService.shared.generateMemoirBookForeword(
                    userName: author,
                    bookTitle: finalTitle,
                    diarySummaries: summaries
                ), !aiForeword.isEmpty {
                    forewordText = aiForeword
                }
            }

            await MainActor.run {
                statusText = "正在排版封面、目录与图文篇章..."
            }

            let filename = "\(PDFDiaryGenerator.sanitizedFilename(from: finalTitle))_传家纪念册.pdf"
            let destURL = LocalMemoirStore.pdfURL(for: filename)

            do {
                let url = try MemoirBookPDFGenerator.generateMemoirBookPDF(
                    bookTitle: finalTitle,
                    authorName: author,
                    foreword: forewordText,
                    entries: targetEntries,
                    destinationURL: destURL
                )
                await MainActor.run {
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    isGenerating = false
                    generatedBookItem = ShareableFileItem(url: url)
                }
            } catch {
                await MainActor.run {
                    isGenerating = false
                    errorMessage = "生成纪念册时遇到一点小状况，请再试一次哦。"
                }
            }
        }
    }
}
