import SwiftUI

/// Enlarged voice transcription review & proactive AI clarification overlay.
/// The moment voice input finishes, AI inspects the transcript against the chat context,
/// proactively asks a warm clarifying question about any potentially misrecognized dialect/detail
/// (and speaks it softly if auto-speak is on), and lets the elder simply hold to answer by voice!
struct VoiceTranscriptReviewOverlay: View {
    let session: VoiceReviewSession
    let userName: String
    let onDismiss: () -> Void

    @State private var currentText: String = ""
    @State private var isManualEditing: Bool = false
    @FocusState private var isEditorFocused: Bool

    // Proactive AI inspection & questioning state
    @State private var isInspectingTranscript: Bool = false
    @State private var aiQuestionText: String? = nil
    @State private var aiNeedsClarification: Bool = false
    @State private var aiSuggestedText: String? = nil
    @State private var inspectionTask: Task<Void, Never>? = nil

    // Voice answer / correction recording state
    @State private var speechService = SpeechRecognizerService()
    @State private var isRecordingCorrection: Bool = false
    @State private var isCancellingCorrection: Bool = false
    @State private var correctionStartTime: Date? = nil
    @State private var pressStartGlobalY: CGFloat? = nil
    @State private var startTask: Task<Void, Never>? = nil

    // AI revision state
    @State private var isApplyingCorrection: Bool = false
    @State private var changeSummaryBadge: String? = nil
    @State private var inlineHintMessage: String? = nil
    @State private var didHighlightUpdate: Bool = false
    @State private var cardVisible: Bool = false

    private var tts: TextToSpeechService { TextToSpeechService.shared }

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
            Color.black.opacity(cardVisible ? 0.44 : 0.0)
                .background(.ultraThinMaterial.opacity(cardVisible ? 0.86 : 0.0))
                .ignoresSafeArea()
                .onTapGesture {
                    if isEditorFocused {
                        isEditorFocused = false
                    }
                }

            VStack(spacing: 0) {
                Spacer(minLength: 18)

                VStack(alignment: .leading, spacing: 15) {
                    // Header
                    HStack(alignment: .center) {
                        HStack(spacing: 8) {
                            Image(systemName: "bubble.left.and.text.bubble.right.fill")
                                .font(.system(size: 19, weight: .bold))
                                .foregroundStyle(AppTheme.accent)
                            Text(L("核对一下您刚才的话", "Review What You Said"))
                                .font(.system(size: 20.5, weight: .bold, design: .rounded))
                                .foregroundStyle(AppTheme.primaryText)
                                .lineLimit(1)
                                .minimumScaleFactor(0.82)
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
                        .accessibilityLabel(L("取消发送", "Cancel"))
                    }

                    // 1. Proactive AI Clarifying Question Bubble (Human-like warm check!)
                    aiClarificationCard

                    // 2. Enlarged High-Contrast Transcript Box
                    enlargedTranscriptCard

                    // 3. Status / Change Summary / Inline Hint
                    if isApplyingCorrection {
                        HStack(spacing: 10) {
                            ProgressView()
                                .tint(AppTheme.accent)
                            Text(L("正在听懂您的回答并帮您修改...", "Updating your transcript..."))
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
                        .padding(.vertical, 9)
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

                    // 4. Primary Zero-Gap Hold Button: Answer AI's Question or Correct Anything
                    if !isManualEditing {
                        holdToAnswerOrCorrectButton
                    }

                    // 5. Bottom Action Buttons: Cancel vs Confirm Send (Always usable immediately!)
                    HStack(spacing: 12) {
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            closeOverlay()
                        } label: {
                            Text(L("重说 / 取消", "Redo / Cancel"))
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(AppTheme.primaryText)
                                .lineLimit(1)
                                .minimumScaleFactor(0.82)
                                .padding(.horizontal, 8)
                                .frame(maxWidth: .infinity)
                                .frame(height: 52)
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
                            inspectionTask?.cancel()
                            speechService.cancelRecording()
                            tts.stop()

                            // Persist the elder's real `.m4a` original storytelling clip paired with corrected text!
                            var savedClip: ElderVoiceClip? = nil
                            if let tempURL = session.capturedAudioURL,
                               let persistedFilename = LocalMemoirStore.persistVoiceClip(from: tempURL) {
                                savedClip = ElderVoiceClip(
                                    filename: persistedFilename,
                                    transcript: finalText,
                                    durationSeconds: max(0.5, session.capturedDuration)
                                )
                            }

                            let confirmAction = session.onConfirm
                            onDismiss()
                            confirmAction(finalText, savedClip)
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "paperplane.fill")
                                    .font(.system(size: 16, weight: .semibold))
                                Text(session.confirmButtonTitle)
                                    .font(.system(size: 17.5, weight: .bold))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.82)
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .frame(maxWidth: .infinity)
                            .frame(height: 52)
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
                .padding(.horizontal, 16)
                .padding(.bottom, 22)
                .scaleEffect(cardVisible ? 1.0 : 0.92, anchor: .bottom)
                .opacity(cardVisible ? 1.0 : 0.0)
                .offset(y: cardVisible ? 0 : 28)
            }
        }
        .onAppear {
            currentText = session.initialText
            withAnimation(.spring(response: 0.40, dampingFraction: 0.82)) {
                cardVisible = true
            }
            runInitialAIInspection()
        }
        .onDisappear {
            inspectionTask?.cancel()
            startTask?.cancel()
            speechService.cancelRecording()
            if tts.speakingID?.hasPrefix("voice_review_") == true
                || tts.loadingID?.hasPrefix("voice_review_") == true {
                tts.stop()
            }
        }
    }

    // MARK: - Proactive AI Clarifying Question Bubble

    @ViewBuilder
    private var aiClarificationCard: some View {
        if isInspectingTranscript {
            HStack(spacing: 10) {
                ProgressView()
                    .tint(AppTheme.accent)
                Text(L("小助手正在核对细节，看看有没有听岔的地方...", "Checking details to make sure everything was heard right..."))
                    .font(.system(size: 15.5, weight: .medium))
                    .foregroundStyle(AppTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppTheme.surfaceMuted.opacity(0.75))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .transition(.opacity)
        } else if let question = aiQuestionText, !question.isEmpty {
            let speakKey = "voice_review_\(session.id.uuidString)"
            let isSpeaking = tts.speakingID == speakKey
            let isLoadingVoice = tts.loadingID == speakKey

            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: aiNeedsClarification ? "questionmark.bubble.fill" : "sparkles")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(aiNeedsClarification ? AppTheme.accent : Color(red: 0.22, green: 0.56, blue: 0.36))
                        .padding(.top, 2)

                    Text(question)
                        .font(.system(size: 17.5, weight: .medium))
                        .foregroundStyle(AppTheme.primaryText)
                        .lineSpacing(5)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        tts.toggleSpeak(id: speakKey, text: question)
                    } label: {
                        Group {
                            if isLoadingVoice {
                                ProgressView()
                                    .scaleEffect(0.75)
                                    .tint(AppTheme.accent)
                            } else {
                                Image(systemName: isSpeaking ? "stop.circle.fill" : "speaker.wave.2.fill")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(isSpeaking ? AppTheme.accent : AppTheme.secondaryText)
                            }
                        }
                        .frame(width: 32, height: 32)
                        .background(AppTheme.cardSurface.opacity(0.85))
                        .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(isSpeaking
                                        ? L("停止播报问题", "Stop reading question")
                                        : L("播报小助手的核对问题", "Read assistant's check aloud"))
                }

                // One-tap smart fix button when AI has a high-confidence dialect correction guess
                if aiNeedsClarification,
                   let suggestion = aiSuggestedText?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !suggestion.isEmpty,
                   suggestion != currentText.trimmingCharacters(in: .whitespacesAndNewlines) {
                    Button {
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        tts.stop()
                        withAnimation(.spring(response: 0.32, dampingFraction: 0.84)) {
                            currentText = suggestion
                            aiNeedsClarification = false
                            aiSuggestedText = nil
                            aiQuestionText = L(
                                "太好啦！已经按这个意思帮您改准确了，看看现在没问题就可以直接发送啦～",
                                "Great! I've updated it for you. If it looks good, go ahead and tap send."
                            )
                            changeSummaryBadge = L("已一键采纳建议修改", "Suggested correction applied")
                            didHighlightUpdate = true
                        }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
                            withAnimation(.easeOut(duration: 0.45)) {
                                didHighlightUpdate = false
                            }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "wand.and.stars")
                                .font(.system(size: 14, weight: .semibold))
                            Text(L("没错，直接改成：\(suggestion)", "Yes, update to: \(suggestion)"))
                                .font(.system(size: 15, weight: .semibold))
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                        }
                        .foregroundStyle(AppTheme.accent)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(AppTheme.cardSurface)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(AppTheme.accent.opacity(0.40), lineWidth: 1.2)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                aiNeedsClarification
                ? Color(red: 1.0, green: 0.962, blue: 0.922)
                : Color(red: 0.935, green: 0.972, blue: 0.945)
            )
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(
                        aiNeedsClarification
                        ? AppTheme.accent.opacity(0.32)
                        : Color(red: 0.22, green: 0.56, blue: 0.36).opacity(0.22),
                        lineWidth: 1.2
                    )
            )
            .transition(.opacity.combined(with: .move(edge: .top)))
        }
    }

    // MARK: - Enlarged Transcript Display / Optional Manual Edit

    private var enlargedTranscriptCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L("您刚才说的文字（放大显示）", "Your Transcript"))
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(AppTheme.secondaryText)
                    .lineLimit(1)

                Spacer()

                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    tts.stop()
                    withAnimation(.easeInOut(duration: 0.2)) {
                        isManualEditing.toggle()
                        isEditorFocused = isManualEditing
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: isManualEditing ? "checkmark" : "pencil")
                            .font(.system(size: 12.5, weight: .semibold))
                        Text(isManualEditing ? L("完成编辑", "Done") : L("手动微调", "Edit"))
                            .font(.system(size: 13.5, weight: .semibold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(AppTheme.accent)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(AppTheme.accentSoftFill)
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .fixedSize(horizontal: true, vertical: false)
                .disabled(isApplyingCorrection || isRecordingCorrection)
            }

            if isManualEditing {
                TextEditor(text: $currentText)
                    .focused($isEditorFocused)
                    .font(.system(size: 22.5, weight: .medium, design: .rounded))
                    .foregroundStyle(AppTheme.primaryText)
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 96, maxHeight: 165)
                    .tint(AppTheme.accent)
                    .toolbar {
                        ToolbarItemGroup(placement: .keyboard) {
                            Spacer()
                            Button {
                                isEditorFocused = false
                                isManualEditing = false
                            } label: {
                                Label(L("收起键盘", "Hide"), systemImage: "keyboard.chevron.compact.down")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(AppTheme.accent)
                            }
                        }
                    }
            } else {
                ScrollView(.vertical, showsIndicators: true) {
                    Text(currentText)
                        .font(.system(size: 23.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(AppTheme.primaryText)
                        .lineSpacing(7)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                        .padding(.vertical, 2)
                }
                .frame(minHeight: 84, maxHeight: 160)
            }
        }
        .padding(15)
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

    // MARK: - Zero-Gap Hold-to-Answer / Correct Button

    private var holdToAnswerOrCorrectButton: some View {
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
                        Text(L("松开取消本次回答", "Release to cancel"))
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                    } else {
                        VoiceWaveformCapsuleView(audioLevel: speechService.audioLevel)
                            .frame(height: 26)
                    }

                    Spacer(minLength: 4)

                    Text(isCancellingCorrection ? L("取消", "Cancel") : L("松开修改", "Release"))
                        .font(.system(size: 15.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.95))
                        .fixedSize()
                }
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity)
                .frame(height: 60)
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
                        Text(aiNeedsClarification
                             ? L("按住回答小助手，帮您改准确", "Hold to answer & fix")
                             : L("按住告诉 AI 哪里需要修改", "Hold to tell AI what to fix"))
                            .font(.system(size: 17.5, weight: .bold, design: .rounded))
                            .foregroundStyle(AppTheme.accent)
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                        Text(aiNeedsClarification
                             ? L("直接像聊天一样回答就行，不用打字", "Just speak naturally — no typing needed")
                             : L("例如：「不是洗胡，是西湖」或补充一句话", "e.g., \"Change West Lock to West Lake\""))
                            .font(.system(size: 13.5))
                            .foregroundStyle(AppTheme.secondaryText)
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                    }

                    Spacer()

                    Image(systemName: "hand.tap.fill")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(AppTheme.accent.opacity(0.75))
                }
                .padding(.horizontal, 15)
                .frame(maxWidth: .infinity)
                .frame(height: 60)
                .background(Color(red: 1.0, green: 0.965, blue: 0.935))
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(AppTheme.accent.opacity(0.42), lineWidth: 1.5)
                )
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        // Floating live transcription bubble above the hold button while speaking answer/correction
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

                            Text(liveText.isEmpty ? L("正在听您说，说完松手我立刻改好...", "Listening... Release when done to apply...") : liveText)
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
                        Text(isCancellingCorrection
                             ? L("松手将取消本次修改 · 手指下滑可恢复", "Release to cancel · Slide down to keep")
                             : L("上滑可取消本次修改", "Slide up to cancel"))
                            .font(.system(size: 14, weight: .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                    }
                    .foregroundStyle(isCancellingCorrection ? Color(red: 0.86, green: 0.22, blue: 0.20) : AppTheme.secondaryText)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(AppTheme.cardSurface.opacity(0.96))
                    .clipShape(Capsule())
                    .shadow(color: Color.black.opacity(0.10), radius: 8, y: 3)
                }
                .padding(.bottom, 68)
                .allowsHitTesting(false)
                .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        // Instant 0ms finger-down hold gesture in GLOBAL screen coordinates:
        // Immune to any view layout shift — a stationary finger ALWAYS has deltaY == 0
        // and can NEVER accidentally trigger upward-swipe cancellation!
        .gesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .global)
                .onChanged { value in
                    guard !isApplyingCorrection else { return }
                    if !isRecordingCorrection {
                        pressStartGlobalY = value.startLocation.y
                        beginCorrectionRecording()
                    }
                    let startY = pressStartGlobalY ?? value.startLocation.y
                    let globalDeltaY = value.location.y - startY
                    let shouldCancel = globalDeltaY < -68
                    if shouldCancel != isCancellingCorrection {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        withAnimation(.easeInOut(duration: 0.16)) {
                            isCancellingCorrection = shouldCancel
                        }
                    }
                }
                .onEnded { _ in
                    pressStartGlobalY = nil
                    finishCorrectionRecording()
                }
        )
        .disabled(isApplyingCorrection)
        .opacity(isApplyingCorrection ? 0.6 : 1.0)
        .animation(.spring(response: 0.24, dampingFraction: 0.82), value: isRecordingCorrection)
        .animation(.easeInOut(duration: 0.16), value: isCancellingCorrection)
        .zIndex(isRecordingCorrection ? 30 : 2)
    }

    // MARK: - Proactive AI Inspection

    private func runInitialAIInspection() {
        let transcript = session.initialText
        isInspectingTranscript = true

        inspectionTask?.cancel()
        inspectionTask = Task {
            do {
                let result = try await CommandCodeAIService.shared.inspectVoiceTranscript(
                    transcript: transcript,
                    recentContext: session.recentContext,
                    knownMemory: session.knownMemory,
                    userName: userName,
                    globalFamilySummary: session.globalFamilySummary
                )
                guard !Task.isCancelled else { return }

                let cleanQuestion = result.aiQuestion
                    .replacingOccurrences(of: "**", with: "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let cleanSuggestion = result.suggestedText?.trimmingCharacters(in: .whitespacesAndNewlines)

                await MainActor.run {
                    // Never shift layout or start TTS if the user has already started speaking or applying a correction!
                    guard !isRecordingCorrection, !isApplyingCorrection else {
                        isInspectingTranscript = false
                        return
                    }

                    withAnimation(.spring(response: 0.34, dampingFraction: 0.84)) {
                        isInspectingTranscript = false
                        aiNeedsClarification = result.needsClarification
                        aiQuestionText = cleanQuestion.isEmpty
                            ? L("我听清楚啦，您看看上面文字对不对，有要改的地方按住下面告诉我一声就行～",
                                "Got it loud and clear! Check the text above — hold the button below if you'd like to fix anything.")
                            : cleanQuestion
                        aiSuggestedText = (cleanSuggestion?.isEmpty == false) ? cleanSuggestion : nil
                    }

                    // Gently read AI's clarifying question aloud with our warm human voice
                    // (only if user hasn't started recording or manual editing)
                    if !isRecordingCorrection, !isManualEditing, let spoken = aiQuestionText {
                        tts.autoSpeakIfEnabled(id: "voice_review_\(session.id.uuidString)", text: spoken)
                    }
                }
            } catch {
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard !isRecordingCorrection, !isApplyingCorrection else {
                        isInspectingTranscript = false
                        return
                    }
                    withAnimation(.easeInOut(duration: 0.2)) {
                        isInspectingTranscript = false
                        aiNeedsClarification = false
                        aiQuestionText = L(
                            "您可以核对一下上面文字，有方言听岔或想改的地方，直接按住下面按钮告诉我～",
                            "Please check your transcript above. Hold the button below anytime to fix a word or add details."
                        )
                    }
                }
            }
        }
    }

    // MARK: - Recording & AI Correction Logic

    private func beginCorrectionRecording() {
        // Immediately cancel any pending AI inspection & stop AI voice so the card never expands or speaks mid-hold
        inspectionTask?.cancel()
        inspectionTask = nil
        isInspectingTranscript = false
        tts.stop(deactivateSession: false)
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        correctionStartTime = Date()
        inlineHintMessage = nil

        withAnimation(.spring(response: 0.24, dampingFraction: 0.80)) {
            isRecordingCorrection = true
            isCancellingCorrection = false
        }

        startTask?.cancel()
        startTask = Task {
            let started = await speechService.startRecording(captureOriginalAudio: false)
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
                        inlineHintMessage = L(
                            "请一直按住按钮说完再松手哦（直接回答问题或告诉哪里错就行）",
                            "Please hold the button while speaking, then release when done."
                        )
                    } else {
                        inlineHintMessage = speechService.errorMessage ?? L(
                            "刚才没听清楚，您可以按住按钮再说一次哦",
                            "Didn't catch that. Please hold the button and try again."
                        )
                    }
                    return
                }
                applyAICorrection(instruction: instruction)
            }
        }
    }

    private func applyAICorrection(instruction: String) {
        let originalSnapshot = currentText
        let questionSnapshot = aiQuestionText
        inspectionTask?.cancel()

        withAnimation(.easeInOut(duration: 0.2)) {
            isInspectingTranscript = false
            isApplyingCorrection = true
            changeSummaryBadge = nil
            inlineHintMessage = nil
        }

        Task {
            do {
                let result = try await CommandCodeAIService.shared.correctVoiceTranscript(
                    originalText: originalSnapshot,
                    correctionInstruction: instruction,
                    previousAIQuestion: questionSnapshot,
                    userName: userName
                )
                let updated = result.correctedText.trimmingCharacters(in: .whitespacesAndNewlines)
                let summary = result.changeSummary.trimmingCharacters(in: .whitespacesAndNewlines)
                let followUp = result.followUpNote?
                    .replacingOccurrences(of: "**", with: "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)

                await MainActor.run {
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.84)) {
                        isApplyingCorrection = false
                        if !updated.isEmpty {
                            currentText = updated
                        }
                        aiNeedsClarification = false
                        aiSuggestedText = nil
                        changeSummaryBadge = summary.isEmpty ? L("已按您的说明修改准确", "Updated as requested") : summary
                        if let followUp, !followUp.isEmpty {
                            aiQuestionText = followUp
                        }
                        didHighlightUpdate = true
                    }

                    if let followUp, !followUp.isEmpty, !isRecordingCorrection {
                        tts.autoSpeakIfEnabled(
                            id: "voice_review_followup_\(UUID().uuidString)",
                            text: followUp
                        )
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
                            ?? L("修改时网络稍微慢了一点，请再按住说一次哦。", "The network was a bit slow. Please hold and try again.")
                    }
                }
            }
        }
    }

    private func closeOverlay() {
        isEditorFocused = false
        inspectionTask?.cancel()
        startTask?.cancel()
        speechService.cancelRecording()
        tts.stop()
        if let tempURL = session.capturedAudioURL {
            try? FileManager.default.removeItem(at: tempURL)
        }
        withAnimation(.spring(response: 0.28, dampingFraction: 0.88)) {
            cardVisible = false
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
            onDismiss()
        }
    }
}
