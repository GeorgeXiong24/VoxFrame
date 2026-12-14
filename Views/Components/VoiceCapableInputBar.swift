import SwiftUI

/// PreferenceKey to measure the input box frame in a parent coordinate space (for orb condensation & flight).
struct InputBoxFramePreferenceKey: PreferenceKey {
    static var defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if next != .zero {
            value = next
        }
    }
}

/// Reusable elderly-friendly text + native Apple Speech-to-Text input box.
/// Live transcription card floats ABOVE the input capsule via overlay so the orange recording bar
/// NEVER shifts downward or clips off the bottom of the screen (including inside ScrollViews like DiaryDetailView).
struct VoiceCapableInputBar: View {
    @Binding var text: String
    var placeholderFocused: String = "说点什么，聊聊这张照片..."
    var placeholderIdle: String = "长按输入框可进行语音输入"
    var isDisabled: Bool = false
    var coordinateSpaceName: String? = nil
    var focusTrigger: Int = 0
    var onSubmit: (_ submittedText: String, _ isVoice: Bool) -> Void
    var onToastMessage: ((String) -> Void)? = nil

    @State private var speechService = SpeechRecognizerService()
    @State private var isVoiceRecording: Bool = false
    @State private var isVoiceCancelling: Bool = false
    @State private var voiceStartTask: Task<Void, Never>? = nil
    @FocusState private var isInputFocused: Bool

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
            if isVoiceRecording {
                HStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(Color.white.opacity(0.22))
                            .frame(width: 38, height: 38)
                        Image(systemName: isVoiceCancelling ? "xmark" : "mic.fill")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(.white)
                    }

                    if isVoiceCancelling {
                        Text("松开取消")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(.white)
                    } else {
                        VoiceWaveformCapsuleView()
                            .frame(height: 26)
                    }

                    Spacer(minLength: 4)

                    Text(isVoiceCancelling ? "取消区域" : "松开结束")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.95))
                }
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity)
                .frame(height: 56)
                .background(isVoiceCancelling ? cancelGradient : AppTheme.accentGradient)
                .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                .shadow(
                    color: Color.black.opacity(0.12),
                    radius: 10,
                    x: 0,
                    y: 4
                )
                .transition(.scale(scale: 0.97).combined(with: .opacity))
            } else {
                HStack(spacing: 10) {
                    TextField(
                        "",
                        text: $text,
                        prompt: Text(isInputFocused ? placeholderFocused : placeholderIdle)
                            .foregroundStyle(Color.gray.opacity(0.82))
                    )
                    .focused($isInputFocused)
                    .disabled(isDisabled)
                    .font(.system(size: 19))
                    .foregroundStyle(AppTheme.primaryText)
                    .tint(AppTheme.accent)
                    .submitLabel(.send)
                    .onSubmit {
                        submitTypedText()
                    }

                    if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isDisabled {
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            submitTypedText()
                        } label: {
                            Image(systemName: "arrow.up")
                                .font(.system(size: 17, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 38, height: 38)
                                .background(AppTheme.accent)
                                .clipShape(Circle())
                        }
                        .transition(.scale.combined(with: .opacity))
                        .accessibilityLabel("发送消息")
                    }
                }
                .padding(.horizontal, 18)
                .frame(maxWidth: .infinity)
                .frame(height: 56)
                .background(AppTheme.cardSurface)
                .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .strokeBorder(
                            isInputFocused ? AppTheme.accent.opacity(0.65) : AppTheme.cardBorder,
                            lineWidth: isInputFocused ? 1.4 : 1
                        )
                )
                .shadow(color: Color.black.opacity(0.04), radius: 8, x: 0, y: 2)
            }
        }
        .frame(height: 56)
        // Floating live transcription + slide-up cancel overlay anchored strictly ABOVE the capsule
        // so the capsule stays completely stationary under the user's thumb (never pushed off-screen!)
        .overlay(alignment: .bottom) {
            if isVoiceRecording {
                VStack(spacing: 8) {
                    if !isVoiceCancelling {
                        let liveText = speechService.recognizedText.trimmingCharacters(in: .whitespacesAndNewlines)
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: "waveform")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(AppTheme.accent)
                                .padding(.top, 2)

                            Text(liveText.isEmpty ? "正在听您说，说完松手即可发送..." : liveText)
                                .font(.system(size: 19, weight: liveText.isEmpty ? .regular : .medium))
                                .foregroundStyle(liveText.isEmpty ? AppTheme.secondaryText : AppTheme.primaryText)
                                .multilineTextAlignment(.leading)
                                .lineLimit(4)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 13)
                        .background(AppTheme.cardSurface)
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .stroke(AppTheme.accent.opacity(0.32), lineWidth: 1.4)
                        )
                        .shadow(color: AppTheme.primaryText.opacity(0.14), radius: 16, y: 6)
                    }

                    HStack(spacing: 6) {
                        Image(systemName: isVoiceCancelling ? "xmark.circle.fill" : "arrow.up")
                            .font(.system(size: 15, weight: .semibold))
                        Text(isVoiceCancelling ? "松开取消语音输入" : "上滑可取消输入")
                            .font(.system(size: 15.5, weight: .semibold))
                    }
                    .foregroundStyle(isVoiceCancelling ? Color(red: 0.86, green: 0.22, blue: 0.20) : AppTheme.secondaryText)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(AppTheme.cardSurface.opacity(0.95))
                    .clipShape(Capsule())
                    .shadow(color: AppTheme.primaryText.opacity(0.08), radius: 8, y: 3)
                }
                .padding(.bottom, 66)
                .allowsHitTesting(false)
                .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .background {
            if let spaceName = coordinateSpaceName {
                GeometryReader { proxy in
                    Color.clear.preference(
                        key: InputBoxFramePreferenceKey.self,
                        value: proxy.frame(in: .named(spaceName))
                    )
                }
            }
        }
        .overlay {
            if !isInputFocused && !isDisabled {
                RoundedRectangle(cornerRadius: 30, style: .continuous)
                    .fill(Color.clear)
                    .contentShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
                    .onTapGesture {
                        isInputFocused = true
                    }
                    .simultaneousGesture(
                        LongPressGesture(minimumDuration: 0.24)
                            .sequenced(before: DragGesture(minimumDistance: 0))
                            .onChanged { value in
                                switch value {
                                case .second(true, let drag):
                                    if !isVoiceRecording {
                                        beginVoiceRecording()
                                    }
                                    let shouldCancel = (drag?.translation.height ?? 0) < -48
                                    if shouldCancel != isVoiceCancelling {
                                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                        withAnimation(.easeInOut(duration: 0.18)) {
                                            isVoiceCancelling = shouldCancel
                                        }
                                    }
                                default:
                                    break
                                }
                            }
                            .onEnded { _ in
                                finishVoiceRecording()
                            }
                    )
            }
        }
        .onChange(of: focusTrigger) { _, newValue in
            if newValue > 0 && !isDisabled {
                isInputFocused = true
            }
        }
        .animation(.spring(response: 0.34, dampingFraction: 0.82), value: isInputFocused)
        .animation(.spring(response: 0.28, dampingFraction: 0.78), value: isVoiceRecording)
        .animation(.easeInOut(duration: 0.18), value: isVoiceCancelling)
        .opacity(isDisabled ? 0.65 : 1.0)
        .zIndex(isVoiceRecording ? 20 : 1)
    }

    private func submitTypedText() {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isDisabled else { return }
        text = ""
        isInputFocused = false
        onSubmit(trimmed, false)
    }

    private func beginVoiceRecording() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
            isVoiceRecording = true
            isVoiceCancelling = false
        }

        voiceStartTask?.cancel()
        voiceStartTask = Task {
            let started = await speechService.startRecording()
            if !started && !Task.isCancelled {
                await MainActor.run {
                    withAnimation(.spring(response: 0.30, dampingFraction: 0.84)) {
                        isVoiceRecording = false
                        isVoiceCancelling = false
                    }
                    if let err = speechService.errorMessage {
                        onToastMessage?(err)
                    }
                }
            }
        }
    }

    private func finishVoiceRecording() {
        guard isVoiceRecording else { return }
        let cancelled = isVoiceCancelling
        UIImpactFeedbackGenerator(style: cancelled ? .rigid : .light).impactOccurred()

        withAnimation(.spring(response: 0.30, dampingFraction: 0.84)) {
            isVoiceRecording = false
            isVoiceCancelling = false
        }

        voiceStartTask?.cancel()
        if cancelled {
            speechService.cancelRecording()
            return
        }

        Task {
            let finalTranscript = await speechService.stopRecordingAndFinalize()
            await MainActor.run {
                if !finalTranscript.isEmpty {
                    onSubmit(finalTranscript, true)
                } else {
                    onToastMessage?(speechService.errorMessage ?? "没听清您说什么，可以按住再说一次哦")
                }
            }
        }
    }
}

// MARK: - Animated Voice Waveform

struct VoiceWaveformCapsuleView: View {
    private let barCount = 12

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.08)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            HStack(spacing: 4) {
                ForEach(0..<barCount, id: \.self) { index in
                    let wave = abs(sin(t * 5.2 + Double(index) * 0.62))
                    let height = 7 + CGFloat(wave) * 19
                    Capsule()
                        .fill(Color.white.opacity(0.92))
                        .frame(width: 4, height: height)
                }
            }
        }
    }
}
