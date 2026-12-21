import SwiftUI

/// Full-screen warm elderly-friendly "点脸认亲" overlay.
/// Elders tap any Vision-detected face box on the photo, then either tap a known family member's chip
/// (from GlobalMemoryBook) or tap once to say who it is by voice!
struct PhotoFaceTaggingOverlay: View {
    let image: UIImage
    let initialTags: [PhotoFaceTag]
    let knownPeople: [KnownPersonProfile]
    let onSave: ([PhotoFaceTag]) -> Void
    let onDismiss: () -> Void

    @State private var tags: [PhotoFaceTag] = []
    @State private var selectedTagID: UUID? = nil
    @State private var customNameInput: String = ""
    @State private var speechService = SpeechRecognizerService()
    @State private var isListeningName: Bool = false
    @State private var voiceHint: String? = nil

    private var selectedTagIndex: Int? {
        guard let selectedTagID else { return nil }
        return tags.firstIndex(where: { $0.id == selectedTagID })
    }

    private var quickSuggestionNames: [String] {
        var list: [String] = ["我本人"]
        let defaultRelatives = ["老伴", "儿子", "女儿", "孙子", "孙女", "老同学"]
        for person in knownPeople.prefix(10) {
            if !list.contains(person.displayName) {
                list.append(person.displayName)
            }
        }
        for rel in defaultRelatives where list.count < 10 {
            if !list.contains(rel) {
                list.append(rel)
            }
        }
        return list
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.88)
                .ignoresSafeArea()

            VStack(spacing: 14) {
                // Top Header Bar
                HStack {
                    Button {
                        stopVoiceIfNeeded()
                        onDismiss()
                    } label: {
                        Text("取消")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                            .frame(height: 44)
                            .background(Color.white.opacity(0.16))
                            .clipShape(Capsule())
                    }

                    Spacer()

                    VStack(spacing: 2) {
                        Text("点脸认亲")
                            .font(.system(size: 20, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                        Text("轻点照片上的人脸框，告诉我他是谁")
                            .font(.system(size: 13))
                            .foregroundStyle(.white.opacity(0.78))
                    }

                    Spacer()

                    Button {
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        stopVoiceIfNeeded()
                        onSave(tags)
                    } label: {
                        Text("完成")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 18)
                            .frame(height: 44)
                            .background(AppTheme.accentGradient)
                            .clipShape(Capsule())
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)

                // Photo canvas with exact aspect-fitted face bounding boxes
                GeometryReader { geo in
                    let imgAspect = image.size.width / max(image.size.height, 1)
                    let boxAspect = geo.size.width / max(geo.size.height, 1)
                    let drawW: CGFloat = imgAspect > boxAspect ? geo.size.width : geo.size.height * imgAspect
                    let drawH: CGFloat = imgAspect > boxAspect ? geo.size.width / max(imgAspect, 0.01) : geo.size.height

                    ZStack {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .frame(width: drawW, height: drawH)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .overlay {
                                ZStack(alignment: .topLeading) {
                                    ForEach(Array(tags.enumerated()), id: \.element.id) { idx, tag in
                                        let rect = tag.normalizedRect
                                        let boxW = max(38, rect.width * drawW)
                                        let boxH = max(38, rect.height * drawH)
                                        let boxX = rect.origin.x * drawW
                                        let boxY = rect.origin.y * drawH
                                        let isSelected = (tag.id == selectedTagID)

                                        ZStack(alignment: .bottom) {
                                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                .fill(isSelected ? AppTheme.accentLight.opacity(0.20) : Color.white.opacity(0.08))
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                        .stroke(
                                                            isSelected ? AppTheme.accentLight : (tag.isNamed ? Color.white : Color.white.opacity(0.85)),
                                                            style: StrokeStyle(
                                                                lineWidth: isSelected ? 3 : 2,
                                                                dash: tag.isNamed ? [] : [6, 4]
                                                            )
                                                        )
                                                )
                                                .frame(width: boxW, height: boxH)

                                            Text(tag.isNamed ? tag.personName : "点我认人 \(idx + 1)")
                                                .font(.system(size: 13.5, weight: .bold, design: .rounded))
                                                .foregroundStyle(.white)
                                                .lineLimit(1)
                                                .padding(.horizontal, 9)
                                                .padding(.vertical, 4)
                                                .background(
                                                    tag.isNamed
                                                    ? AppTheme.accent
                                                    : (isSelected ? AppTheme.accentLight : Color.black.opacity(0.68))
                                                )
                                                .clipShape(Capsule())
                                                .offset(y: 14)
                                        }
                                        .position(x: boxX + boxW / 2, y: boxY + boxH / 2)
                                        .onTapGesture {
                                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                            selectTag(tag)
                                        }
                                    }
                                }
                            }
                    }
                    .frame(width: geo.size.width, height: geo.size.height)
                }
                .padding(.horizontal, 14)

                // Bottom Person Tagging Control Card
                bottomTagEditorCard
                    .padding(.horizontal, 14)
                    .padding(.bottom, 16)
            }
        }
        .onAppear {
            tags = initialTags
            if let firstUnnamed = initialTags.first(where: { !$0.isNamed }) ?? initialTags.first {
                selectTag(firstUnnamed)
            }
        }
        .onDisappear {
            stopVoiceIfNeeded()
        }
    }

    private var bottomTagEditorCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let idx = selectedTagIndex {
                HStack {
                    Text("正在标注第 \(idx + 1) 位亲友")
                        .font(.system(size: 17.5, weight: .bold, design: .rounded))
                        .foregroundStyle(AppTheme.primaryText)
                    Spacer()
                    if tags[idx].isNamed {
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            tags[idx].personName = ""
                            customNameInput = ""
                        } label: {
                            Text("清除称呼")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(AppTheme.secondaryText)
                        }
                    }
                }

                // Quick one-tap chips from GlobalMemoryBook
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(quickSuggestionNames, id: \.self) { name in
                            let isCurrent = tags[idx].personName == name
                            Button {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                assignName(name, toIndex: idx)
                            } label: {
                                Text(name)
                                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                                    .foregroundStyle(isCurrent ? .white : AppTheme.primaryText)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 8)
                                    .background(isCurrent ? AppTheme.accent : AppTheme.surfaceMuted)
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                // Hands-free 1-tap voice naming + simple manual field
                HStack(spacing: 10) {
                    Button {
                        toggleVoiceNaming(forIndex: idx)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: isListeningName ? "stop.circle.fill" : "mic.fill")
                                .font(.system(size: 16, weight: .bold))
                            Text(isListeningName ? "说完点这里" : "点一下说称呼")
                                .font(.system(size: 16, weight: .bold, design: .rounded))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .frame(height: 46)
                        .background(AppTheme.accentGradient)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(ScalePressButtonStyle())

                    HStack(spacing: 6) {
                        TextField("或输入称呼（如二舅）", text: $customNameInput)
                            .font(.system(size: 16.5))
                            .foregroundStyle(AppTheme.primaryText)
                            .submitLabel(.done)
                            .onSubmit {
                                applyCustomName(toIndex: idx)
                            }

                        if !customNameInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Button("贴上") {
                                applyCustomName(toIndex: idx)
                            }
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(AppTheme.accent)
                        }
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 46)
                    .background(AppTheme.background)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(AppTheme.cardBorder, lineWidth: 1)
                    )
                }

                if let hint = voiceHint {
                    Text(hint)
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(AppTheme.accent)
                }
            } else {
                Text("请轻点上方照片中的任意人脸框进行标注")
                    .font(.system(size: 16.5, weight: .medium))
                    .foregroundStyle(AppTheme.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 8)
            }
        }
        .padding(16)
        .background(AppTheme.cardSurface)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func selectTag(_ tag: PhotoFaceTag) {
        selectedTagID = tag.id
        customNameInput = tag.personName
        voiceHint = nil
    }

    private func assignName(_ rawName: String, toIndex idx: Int) {
        let cleaned = GlobalMemoryBook.normalizePersonName(rawName)
        guard !cleaned.isEmpty, idx < tags.count else { return }
        tags[idx].personName = cleaned
        customNameInput = cleaned
        voiceHint = "已贴上「\(cleaned)」名牌！"

        // Automatically advance to the next unnamed face for smooth elder flow
        if let nextUnnamed = tags.first(where: { !$0.isNamed && $0.id != tags[idx].id }) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                selectTag(nextUnnamed)
            }
        }
    }

    private func applyCustomName(toIndex idx: Int) {
        let trimmed = customNameInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        UIApplication.dismissKeyboard()
        assignName(trimmed, toIndex: idx)
    }

    private func toggleVoiceNaming(forIndex idx: Int) {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        if isListeningName {
            isListeningName = false
            Task {
                let spoken = await speechService.stopRecordingAndFinalize()
                await MainActor.run {
                    let normalized = GlobalMemoryBook.normalizePersonName(spoken)
                    if !normalized.isEmpty {
                        assignName(normalized, toIndex: idx)
                    } else {
                        voiceHint = "没听清称呼，可以再说一次（比如直接说「二舅」）"
                    }
                }
            }
        } else {
            UIApplication.dismissKeyboard()
            isListeningName = true
            voiceHint = "正在听，请说出这位亲友的称呼（例如：二舅、老伴）..."
            Task {
                let started = await speechService.startRecording(captureOriginalAudio: false)
                if !started {
                    await MainActor.run {
                        isListeningName = false
                        voiceHint = speechService.errorMessage ?? "无法启动语音输入"
                    }
                }
            }
        }
    }

    private func stopVoiceIfNeeded() {
        if isListeningName {
            isListeningName = false
            speechService.cancelRecording()
        }
    }
}
