import SwiftUI

/// Enlarged voice transcription review & voice-driven AI correction overlay.
/// Pops up right after long-press voice input finishes so elderly users can clearly read what was recognized,
/// long-press to tell AI which dialect/misrecognized words to fix (without typing!), and then confirm to send.
struct VoiceTranscriptReviewOverlay: View {
    let session: VoiceReviewSession
    let userName: String
    let onDismiss: () -> Void

    @State private var currentText: String = ""
    @State private var isManualEditing: Bool = false
    @FocusState private var isEditorFocused: Bool

    // Voice correction recording state
    @State private var speechService = SpeechRecognizerService()
    @State private var isRecordingCorrection: Bool = false
    @State private var isCancellingCorrection: Bool = false
    @State private var correctionStartTime: Date? = nil
    @State private var startTask: Task<Void, Never>? = nil

    // AI revision state
    @State private var isApplyingCorrection: Bool = false
    @State private var changeSummaryBadge: String? = nil
    @State private var inlineHintMessage: String? = nil
    @State private var didHighlightUpdate: Bool = false
    @State private var cardVisible: Bool = false

    private let cancelGradient = LinearGradient(
        colors: [
            Color(red: 0.92, green: 0.27, blue: 0.25),
            Color(red: 0.80, green: 0.16, blue: 0.18)
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    var body: some View {
        ZStack {
            // Soft dimmed blur backdrop
            Color.black.opacity(cardVisible ? 0.42 : 0.0)
                .background(.ultraThinMaterial.opacity(cardVisible ? 0.85 : 0.0))
                .ignoresSafeArea()
                .onTapGesture {
                    if isEditorFocused {
                        isEditorFocused = false
                    }
                }

            VStack(spacing: 0) {
                Spacer(minLength: 24)

                VStack(alignment: .leading, spacing: 18) {
                    // Header
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 8) {
                                Image(systemName: "waveform.badge.magnifyingglass")
                                    .font(.system(size: 20, weight: .bold))
                                    .foregroundStyle(AppTheme.accent)
                                Text("刚刚您说的是：")
                                    .font(.system(size: 22, weight: .bold, design: .rounded))
                                    .foregroundStyle(AppTheme.primaryText)
                            }
                            Text("有方言或识别错的地方，直接按住下方按钮告诉我就行")
                                .font(.system(size: 14.5))
                                .foregroundStyle(AppTheme.secondaryText)
                        }

                        Spacer(minLength: 8)

                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            closeOverlay()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(AppTheme.secondaryText)
                                .frame(width: 36, height: 36)
                                .background(AppTheme.surfaceMuted)
                                .clipShape(Circle())
                        }
                        .accessibilityLabel("取消发送")
                    }

                    // Enlarged High-Contrast Transcript Box
                    enlargedTranscriptCard

                    // Status / Change Summary / Inline Hint
                    if isApplyingCorrection {
                        HStack(spacing: 10) {
                            ProgressView()
                                .tint(AppTheme.accent)
                            Text("正在听懂您的意思并帮您修改...")
                                .font(.system(size: 15.5, weight: .semibold))
                                .foregroundStyle(AppTheme.accent)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(AppTheme.accentSoftFill)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    } else if let badge = changeSummaryBadge {
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(Color(red: 0.16, green: 0.62, blue: 0.36))
                            Text(badge)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(AppTheme.primaryText)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(red: 0.91, green: 0.97, blue: 0.93))
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))
                    } else if let hint = inlineHintMessage {
                        HStack(spacing: 8) {
                            Image(systemName: "info.circle.fill")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(AppTheme.accent)
                            Text(hint)
                                .font(.system(size: 14.5, weight: .medium))
                                .foregroundStyle(AppTheme.secondaryText)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(AppTheme.surfaceMuted)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .transition(.opacity)
                    }

                    // Primary Voice Correction Hold Button (Zero-gap instant response)
                    if !isManualEditing {
                        holdToCorrectButton
                    }

                    // Bottom Action Buttons: Cancel vs Confirm Send
                    HStack(spacing: 12) {
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            closeOverlay()
                        } label: {
                            Text("重说 / 取消")
                                .font(.system(size: 17.5, weight: .semibold))
                                .foregroundStyle(AppTheme.primaryText)
                                .frame(maxWidth: .infinity)
                                .frame(height: 54)
                                .background(AppTheme.surfaceMuted)
                                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                        .buttonStyle(ScalePressButtonStyle())
                        .disabled(isApplyingCorrection || isRecordingCorrection)

                        Button {
                            let finalText = currentText.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !finalText.isEmpty else { return }
                            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                            isEditorFocused = false
                            speechService.cancelRecording()
                            let confirmAction = session.onConfirm
                            onDismiss()
                            confirmAction(finalText)
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "paperplane.fill")
                                    .font(.system(size: 16, weight: .semibold))
                                Text(session.confirmButtonTitle)
                                    .font(.system(size: 18, weight: .bold))
                            }
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 54)
                            .background(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .fill(AppTheme.accentGradient)
                            )
                            .shadow(color: AppTheme.accent.opacity(0.28), radius: 10, y: 4)
                        }
                        .buttonStyle(ScalePressButtonStyle())
                        .disabled(
                            currentText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            || isApplyingCorrection
                            || isRecordingCorrection
                        )
                        .opacity(
                            (currentText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isApplyingCorrection)
                            ? 0.55 : 1.0
                        )
                    }
                }
                .padding(20)
                .background(AppTheme.cardSurface)
                .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .strokeBorder(AppTheme.cardBorder, lineWidth: 1)
                )
                .shadow(color: Color.black.opacity(0.20), radius: 30, x: 0, y: 14)
                .padding(.horizontal, 18)
                .scaleEffect(cardVisible ? 1.0 : 0.88)
                .opacity(cardVisible ? 1.0 : 0.0)
                .offset(y: cardVisible ? 0 : 24)

                Spacer(minLength: 24)
            }
        }
        .onAppear {
            currentText = session.initialText
            withAnimation(.spring(response: 0.40, dampingFraction: 0.82)) {
                cardVisible = true
            }
        }
        .onDisappear {
            startTask?.cancel()
            speechService.cancelRecording()
        }
    }

    // MARK: - Enlarged Transcript Display / Optional Manual Edit

    private var enlargedTranscriptCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("识别文字（放大预览）")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(AppTheme.secondaryText)

                Spacer()

                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    withAnimation(.easeInOut(duration: 0.2)) {
                        isManualEditing.toggle()
                        isEditorFocused = isManualEditing
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: isManualEditing ? "checkmark" : "pencil")
                            .font(.system(size: 12.5, weight: .semibold))
                        Text(isManualEditing ? "完成编辑" : "手动微调")
                            .font(.system(size: 13.5, weight: .semibold))
                    }
                    .foregroundStyle(AppTheme.accent)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(AppTheme.accentSoftFill)
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(isApplyingCorrection || isRecordingCorrection)
            }

            if isManualEditing {
                TextEditor(text: $currentText)
                    .focused($isEditorFocused)
                    .font(.system(size: 23, weight: .medium, design: .rounded))
                    .foregroundStyle(AppTheme.primaryText)
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 120, maxHeight: 200)
                    .tint(AppTheme.accent)
                    .toolbar {
                        ToolbarItemGroup(placement: .keyboard) {
                            Spacer()
                            Button {
                                isEditorFocused = false
                                isManualEditing = false
                            } label: {
                                Label("收起键盘", systemImage: "keyboard.chevron.compact.down")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(AppTheme.accent)
                            }
                        }
                    }
            } else {
                ScrollView(.vertical, showsIndicators: true) {
                    Text(currentText)
                        .font(.system(size: 24.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(AppTheme.primaryText)
                        .lineSpacing(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                        .padding(.vertical, 2)
                }
                .frame(minHeight: 112, maxHeight: 210)
            }
        }
        .padding(16)
        .background(
            didHighlightUpdate
            ? Color(red: 1.0, green: 0.96, blue: 0.91)
            : AppTheme.background
        )
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(
                    didHighlightUpdate
                    ? AppTheme.accent.opacity(0.65)
                    : (isManualEditing ? AppTheme.accent.opacity(0.55) : AppTheme.cardBorder),
                    lineWidth: didHighlightUpdate || isManualEditing ? 1.8 : 1
                )
        )
        .animation(.easeInOut(duration: 0.35), value: didHighlightUpdate)
    }

    // MARK: - Zero-Gap Hold-to-Correct Button

    private var holdToCorrectButton: some View {
        ZStack {
            if isRecordingCorrection {
                HStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(Color.white.opacity(0.24))
                            .frame(width: 40, height: 40)
                        Image(systemName: isCancellingCorrection ? "xmark" : "mic.fill")
                            .font(.system(size: 19, weight: .bold))
                            .foregroundStyle(.white)
                    }

                    if isCancellingCorrection {
                        Text("松开取消本次修改")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(.white)
                    } else {
                        VoiceWaveformCapsuleView(audioLevel: speechService.audioLevel)
                            .frame(height: 26)
                    }

                    Spacer(minLength: 4)

                    Text(isCancellingCorrection ? "取消" : "松开修改")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.95))
                }
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity)
                .frame(height: 62)
                .background(isCancellingCorrection ? cancelGradient : AppTheme.accentGradient)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .shadow(color: AppTheme.accent.opacity(0.28), radius: 12, y: 5)
            } else {
                HStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(AppTheme.accentSoftFill)
                            .frame(width: 42, height: 42)
                        Image(systemName: "mic.fill")
                            .font(.system(size: 19, weight: .bold))
                            .foregroundStyle(AppTheme.accent)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text("按住告诉 AI 哪里错了")
                            .font(.system(size: 18.5, weight: .bold, design: .rounded))
                            .foregroundStyle(AppTheme.accent)
                        Text("例如：「不是洗胡，是西湖」")
                            .font(.system(size: 13.5))
                            .foregroundStyle(AppTheme.secondaryText)
                    }

                    Spacer()

                    Image(systemName: "hand.tap.fill")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(AppTheme.accent.opacity(0.75))
                }
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity)
                .frame(height: 62)
                .background(Color(red: 1.0, green: 0.965, blue: 0.935))
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(AppTheme.accent.opacity(0.42), lineWidth: 1.5)
                )
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        // Floating live transcription bubble above the hold button while speaking correction
        .overlay(alignment: .bottom) {
            if isRecordingCorrection {
                VStack(spacing: 8) {
                    if !isCancellingCorrection {
                        let liveText = speechService.recognizedText.trimmingCharacters(in: .whitespacesAndNewlines)
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: "waveform")
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(AppTheme.accent)
                                .padding(.top, 2)

                            Text(liveText.isEmpty ? "请说出哪里识别错了，说完松手..." : liveText)
                                .font(.system(size: 18, weight: liveText.isEmpty ? .regular : .medium))
                                .foregroundStyle(liveText.isEmpty ? AppTheme.secondaryText : AppTheme.primaryText)
                                .multilineTextAlignment(.leading)
                                .lineLimit(4)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .background(AppTheme.cardSurface)
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .strokeBorder(AppTheme.accent.opacity(0.35), lineWidth: 1.4)
                        )
                        .shadow(color: Color.black.opacity(0.16), radius: 16, y: 6)
                    }

                    HStack(spacing: 6) {
                        Image(systemName: isCancellingCorrection ? "xmark.circle.fill" : "arrow.up")
                            .font(.system(size: 14, weight: .semibold))
                        Text(isCancellingCorrection ? "松开取消修改" : "上滑可取消本次修改")
                            .font(.system(size: 14.5, weight: .semibold))
                    }
                    .foregroundStyle(isCancellingCorrection ? Color(red: 0.86, green: 0.22, blue: 0.20) : AppTheme.secondaryText)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(AppTheme.cardSurface.opacity(0.96))
                    .clipShape(Capsule())
                    .shadow(color: Color.black.opacity(0.10), radius: 8, y: 3)
                }
                .padding(.bottom, 70)
                .allowsHitTesting(false)
                .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        // Instant 0ms finger-down hold gesture (this button is dedicated solely to hold-to-speak)
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    guard !isApplyingCorrection else { return }
                    if !isRecordingCorrection {
                        beginCorrectionRecording()
                    }
                    let shouldCancel = value.translation.height < -48
                    if shouldCancel != isCancellingCorrection {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        withAnimation(.easeInOut(duration: 0.16)) {
                            isCancellingCorrection = shouldCancel
                        }
                    }
                }
                .onEnded { _ in
                    finishCorrectionRecording()
                }
        )
        .disabled(isApplyingCorrection)
        .opacity(isApplyingCorrection ? 0.6 : 1.0)
        .animation(.spring(response: 0.24, dampingFraction: 0.82), value: isRecordingCorrection)
        .animation(.easeInOut(duration: 0.16), value: isCancellingCorrection)
        .zIndex(isRecordingCorrection ? 30 : 2)
    }

    // MARK: - Recording & AI Correction Logic

    private func beginCorrectionRecording() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        correctionStartTime = Date()
        inlineHintMessage = nil

        withAnimation(.spring(response: 0.24, dampingFraction: 0.80)) {
            isRecordingCorrection = true
            isCancellingCorrection = false
        }

        startTask?.cancel()
        startTask = Task {
            let started = await speechService.startRecording()
            if !started && !Task.isCancelled {
                await MainActor.run {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                        isRecordingCorrection = false
                        isCancellingCorrection = false
                    }
                    if let err = speechService.errorMessage {
                        inlineHintMessage = err
                    }
                }
            }
        }
    }

    private func finishCorrectionRecording() {
        guard isRecordingCorrection else { return }
        let cancelled = isCancellingCorrection
        let elapsed = Date().timeIntervalSince(correctionStartTime ?? Date())
        correctionStartTime = nil

        UIImpactFeedbackGenerator(style: cancelled ? .rigid : .light).impactOccurred()

        withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
            isRecordingCorrection = false
            isCancellingCorrection = false
        }

        startTask?.cancel()
        if cancelled {
            speechService.cancelRecording()
            return
        }

        Task {
            let instruction = await speechService.stopRecordingAndFinalize()
            await MainActor.run {
                if instruction.isEmpty {
                    if elapsed < 0.35 {
                        inlineHintMessage = "请一直按住按钮说话，说完再松手哦（例如：把「洗胡」改成「西湖」）"
                    } else {
                        inlineHintMessage = speechService.errorMessage ?? "刚才没听清楚，您可以按住按钮再说一次哦"
                    }
                    return
                }
                applyAICorrection(instruction: instruction)
            }
        }
    }

    private func applyAICorrection(instruction: String) {
        let originalSnapshot = currentText
        withAnimation(.easeInOut(duration: 0.2)) {
            isApplyingCorrection = true
            changeSummaryBadge = nil
            inlineHintMessage = nil
        }

        Task {
            do {
                let result = try await CommandCodeAIService.shared.correctVoiceTranscript(
                    originalText: originalSnapshot,
                    correctionInstruction: instruction,
                    userName: userName
                )
                let updated = result.correctedText.trimmingCharacters(in: .whitespacesAndNewlines)
                let summary = result.changeSummary.trimmingCharacters(in: .whitespacesAndNewlines)

                await MainActor.run {
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.84)) {
                        isApplyingCorrection = false
                        if !updated.isEmpty {
                            currentText = updated
                        }
                        changeSummaryBadge = summary.isEmpty ? "已按您的要求修改好啦" : summary
                        didHighlightUpdate = true
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
                        withAnimation(.easeOut(duration: 0.45)) {
                            didHighlightUpdate = false
                        }
                    }
                }
            } catch {
                await MainActor.run {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        isApplyingCorrection = false
                        inlineHintMessage = (error as? LocalizedError)?.errorDescription
                            ?? "修改时网络稍微慢了一点，请再按住说一次哦。"
                    }
                }
            }
        }
    }

    private func closeOverlay() {
        isEditorFocused = false
        startTask?.cancel()
        speechService.cancelRecording()
        withAnimation(.spring(response: 0.28, dampingFraction: 0.88)) {
            cardVisible = false
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
            onDismiss()
        }
    }
}
