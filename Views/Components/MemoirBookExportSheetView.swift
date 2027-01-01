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
    @State private var statusText: String = ""
    @State private var generatedBookItem: ShareableFileItem? = nil
    @State private var errorMessage: String? = nil

    private var defaultBookTitle: String {
        L(
            "\(appState.userProfile.displayName)的岁月回忆录",
            "\(appState.userProfile.displayName)'s Life Memoirs"
        )
    }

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
                            Text(L("✦  私家珍藏 · 岁月传家册  ✦", "✦  PRIVATE KEEPSAKE · LIFE MEMOIR  ✦"))
                                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                                .tracking(1.2)
                                .foregroundStyle(AppTheme.accent)
                                .multilineTextAlignment(.center)

                            Text(bookTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                 ? defaultBookTitle
                                 : bookTitle)
                                .font(.system(size: 24, weight: .bold, design: .rounded))
                                .foregroundStyle(AppTheme.primaryText)
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)

                            Text(L(
                                "收录 \(eligibleDiaries.count) 篇回忆 · 自动按年代分章排目录 · A4 打印直出",
                                "\(eligibleDiaries.count) \(eligibleDiaries.count == 1 ? "story" : "stories") · Grouped by era with contents · Print-ready A4 PDF"
                            ))
                                .font(.system(size: 14))
                                .foregroundStyle(AppTheme.secondaryText)
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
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
                            Text(L("纪念册书名", "Book Title"))
                                .font(.system(size: 17, weight: .bold, design: .rounded))
                                .foregroundStyle(AppTheme.primaryText)

                            TextField(L("输入书名", "Enter book title"), text: $bookTitle)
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
                                Text(L("收录范围", "Include Stories"))
                                    .font(.system(size: 17, weight: .bold, design: .rounded))
                                    .foregroundStyle(AppTheme.primaryText)

                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 8) {
                                        filterChip(
                                            title: L("全部日记 (\(appState.diaries.count)篇)", "All Diaries (\(appState.diaries.count))"),
                                            value: nil
                                        )
                                        ForEach(appState.allDiaryPeopleTags, id: \.self) { person in
                                            let cnt = appState.diaries.filter { $0.peopleTags.contains(person) }.count
                                            filterChip(
                                                title: L("关于\(person) (\(cnt)篇)", "With \(person) (\(cnt))"),
                                                value: person
                                            )
                                        }
                                    }
                                }
                            }
                        }

                        // Warm Foreword Toggle
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(L("自动撰写温暖卷首序言", "Generate Warm Foreword"))
                                    .font(.system(size: 17, weight: .bold, design: .rounded))
                                    .foregroundStyle(AppTheme.primaryText)
                                    .fixedSize(horizontal: false, vertical: true)
                                Text(L(
                                    "在扉页生成一段百字暖心寄语（无网络时自动采用经典序言）",
                                    "Adds a heartfelt opening note on the front page (uses a classic foreword offline)"
                                ))
                                    .font(.system(size: 13.5))
                                    .foregroundStyle(AppTheme.secondaryText)
                                    .fixedSize(horizontal: false, vertical: true)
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
                                    Text(statusText.isEmpty ? L("正在编排封面、目录与年代篇章...", "Laying out cover, contents & chapters...") : statusText)
                                        .font(.system(size: 17, weight: .bold))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.80)
                                } else {
                                    Image(systemName: "book.closed.fill")
                                        .font(.system(size: 19, weight: .semibold))
                                    Text(L("生成整本传家纪念册 PDF", "Create Keepsake Book PDF"))
                                        .font(.system(size: 18, weight: .bold, design: .rounded))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.82)
                                }
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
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
            .navigationTitle(L("编撰传家纪念册", "Keepsake Memoir Book"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(L("关闭", "Close")) { dismiss() }
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(AppTheme.accent)
                }
            }
        }
        .onAppear {
            if bookTitle.isEmpty {
                bookTitle = defaultBookTitle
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
                bookTitle = L("和\(value)的温暖光阴", "Memories with \(value)")
            } else {
                bookTitle = defaultBookTitle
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
        statusText = useAIForeword
            ? L("正在撰写卷首序言...", "Writing your foreword...")
            : L("正在排版封面、目录与年代篇章...", "Laying out cover & chapters...")

        let finalTitle = bookTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? defaultBookTitle
            : bookTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let author = appState.userProfile.displayName

        Task {
            var forewordText = MemoirBookPDFGenerator.defaultForeword(userName: author, diaryCount: targetEntries.count)
            if useAIForeword {
                let summaries = targetEntries.map {
                    let meta = [$0.shootingTime, $0.location].filter { !$0.isEmpty }.joined(separator: "·")
                    return meta.isEmpty ? $0.title : "\($0.title) (\(meta))"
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
                statusText = L("正在排版封面、目录与图文篇章...", "Formatting cover, contents & stories...")
            }

            let suffix = L("_传家纪念册.pdf", "_MemoirBook.pdf")
            let filename = "\(PDFDiaryGenerator.sanitizedFilename(from: finalTitle))\(suffix)"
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
                    errorMessage = L("生成纪念册时遇到一点小状况，请再试一次哦。", "Something went wrong creating the book. Please try again.")
                }
            }
        }
    }
}
