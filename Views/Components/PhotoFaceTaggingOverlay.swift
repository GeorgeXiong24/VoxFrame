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
        var list: [String] = [L("我本人", "Me")]
        let defaultRelatives = AppLanguageSettings.shared.isEnglish
            ? ["Spouse", "Son", "Daughter", "Grandson", "Granddaughter", "Old Friend"]
            : ["老伴", "儿子", "女儿", "孙子", "孙女", "老同学"]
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
                HStack(spacing: 8) {
                    Button {
                        stopVoiceIfNeeded()
                        onDismiss()
                    } label: {
                        Text(L("取消", "Cancel"))
                            .font(.system(size: 16.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .padding(.horizontal, 14)
                            .frame(height: 44)
                            .background(Color.white.opacity(0.16))
                            .clipShape(Capsule())
                    }
                    .fixedSize(horizontal: true, vertical: false)

                    Spacer(minLength: 4)

                    VStack(spacing: 2) {
                        Text(L("点脸认亲", "Tag People"))
                            .font(.system(size: 19, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                        Text(L("轻点照片上的人脸框，告诉我他是谁", "Tap a face to name them"))
                            .font(.system(size: 12.5))
                            .foregroundStyle(.white.opacity(0.78))
                            .lineLimit(1)
                            .minimumScaleFactor(0.80)
                    }

                    Spacer(minLength: 4)

                    Button {
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        stopVoiceIfNeeded()
                        onSave(tags)
                    } label: {
                        Text(L("完成", "Done"))
                            .font(.system(size: 16.5, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .padding(.horizontal, 16)
                            .frame(height: 44)
                            .background(AppTheme.accentGradient)
                            .clipShape(Capsule())
                    }
                    .fixedSize(horizontal: true, vertical: false)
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

                                            Text(tag.isNamed ? tag.personName : L("点我认人 \(idx + 1)", "Face \(idx + 1)"))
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
                    Text(L("正在标注第 \(idx + 1) 位亲友", "Tagging Person \(idx + 1)"))
                        .font(.system(size: 17.5, weight: .bold, design: .rounded))
                        .foregroundStyle(AppTheme.primaryText)
                    Spacer()
                    if tags[idx].isNamed {
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            tags[idx].personName = ""
                            customNameInput = ""
                        } label: {
                            Text(L("清除称呼", "Clear"))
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
                                .font(.system(size: 15.5, weight: .bold))
                            Text(isListeningName ? L("说完点这里", "Stop") : L("点一下说称呼", "Say Name"))
                                .font(.system(size: 15.5, weight: .bold, design: .rounded))
                                .lineLimit(1)
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .frame(height: 46)
                        .background(AppTheme.accentGradient)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(ScalePressButtonStyle())
                    .fixedSize(horizontal: true, vertical: false)

                    HStack(spacing: 6) {
                        TextField(L("或输入称呼（如二舅）", "Or type a name..."), text: $customNameInput)
                            .font(.system(size: 16.5))
                            .foregroundStyle(AppTheme.primaryText)
                            .submitLabel(.done)
                            .onSubmit {
                                applyCustomName(toIndex: idx)
                            }

                        if !customNameInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Button(L("贴上", "Save")) {
                                applyCustomName(toIndex: idx)
                            }
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(AppTheme.accent)
                            .fixedSize()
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
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Text(L("请轻点上方照片中的任意人脸框进行标注", "Tap any face box in the photo above to label it"))
                    .font(.system(size: 16.5, weight: .medium))
                    .foregroundStyle(AppTheme.secondaryText)
                    .multilineTextAlignment(.center)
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
        voiceHint = L("已贴上「\(cleaned)」名牌！", "Tagged as \"\(cleaned)\"!")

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
                        voiceHint = L("没听清称呼，可以再说一次（比如直接说「二舅」）", "Didn't catch the name. Try saying it again (e.g., \"Uncle Ben\").")
                    }
                }
            }
        } else {
            UIApplication.dismissKeyboard()
            isListeningName = true
            voiceHint = L("正在听，请说出这位亲友的称呼（例如：二舅、老伴）...", "Listening... Say who this person is (e.g., Mom, Uncle Ben)...")
            Task {
                let started = await speechService.startRecording(captureOriginalAudio: false)
                if !started {
                    await MainActor.run {
                        isListeningName = false
                        voiceHint = speechService.errorMessage ?? L("无法启动语音输入", "Could not start voice input")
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
