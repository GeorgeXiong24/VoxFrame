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
/// Features zero-gap unified touch handling (0ms press acknowledgement + ~0.13s instant voice activation),
/// live audio-reactive waveform floating strictly above the capsule, and a clean keyboard dismiss toolbar.
struct VoiceCapableInputBar: View {
    @Binding var text: String
    var placeholderFocused: String = "说点什么，聊聊这张照片..."
    var placeholderIdle: String = "长按输入框可进行语音输入"
    var isDisabled: Bool = false
    var coordinateSpaceName: String? = nil
    var focusTrigger: Int = 0
    var onSubmit: (_ submittedText: String, _ isVoice: Bool) -> Void
    /// Optional hook to present the enlarged voice transcript review & correction popup before sending.
    var onVoiceTranscriptReady: ((String) -> Void)? = nil
    var onFocusChanged: ((Bool) -> Void)? = nil
    var onRecordingStateChanged: ((Bool) -> Void)? = nil
    var onToastMessage: ((String) -> Void)? = nil

    @State private var speechService = SpeechRecognizerService()
    @State private var isTouchPressing: Bool = false
    @State private var isVoiceRecording: Bool = false
    @State private var isVoiceCancelling: Bool = false
    @State private var holdActivationTask: Task<Void, Never>? = nil
    @State private var voiceStartTask: Task<Void, Never>? = nil
    @State private var gestureCancelledByHorizontalDrag: Bool = false
    @FocusState private var isInputFocused: Bool

    private let cancelGradient = LinearGradient(
        colors: [
            Color(red: 0.92, green: 0.27, blue: 0.25),
            Color(red: 0.80, green: 0.16, blue: 0.18)
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    private var hasTypedText: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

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
                        VoiceWaveformCapsuleView(audioLevel: speechService.audioLevel)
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

                    // Inline keyboard-dismiss button inside the capsule (replaces floating keyboard toolbar
                    // so it NEVER overlaps with the photo picker or background buttons!)
                    if isInputFocused && !isDisabled {
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            isInputFocused = false
                            UIApplication.dismissKeyboard()
                        } label: {
                            Image(systemName: "keyboard.chevron.compact.down")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(AppTheme.secondaryText)
                                .frame(width: 36, height: 36)
                                .background(AppTheme.surfaceMuted)
                                .clipShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .transition(.scale.combined(with: .opacity))
                        .accessibilityLabel("收起键盘")
                    }

                    if hasTypedText && !isDisabled {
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
                .background(isTouchPressing ? Color(red: 1.0, green: 0.968, blue: 0.942) : AppTheme.cardSurface)
                .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .strokeBorder(
                            (isInputFocused || isTouchPressing) ? AppTheme.accent.opacity(0.72) : AppTheme.cardBorder,
                            lineWidth: (isInputFocused || isTouchPressing) ? 1.6 : 1
                        )
                )
                .scaleEffect(isTouchPressing ? 0.985 : 1.0)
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

                            Text(liveText.isEmpty ? "正在听您说，说完松手可核对发送..." : liveText)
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
        // Unified zero-gap touch overlay when keyboard is closed:
        // - 0ms finger-down gives immediate visual acknowledgement (no dead wait!)
        // - ~130ms continuous hold triggers voice recording instantaneously without needing finger movement
        // - Quick tap (< 130ms) focuses the TextField cleanly
        // - Leaves the right-hand Send button unobstructed whenever typed text is present
        .overlay(alignment: .leading) {
            if !isInputFocused && !isDisabled {
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .fill(Color.clear)
                    .contentShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                    .padding(.trailing, (hasTypedText && !isVoiceRecording) ? 56 : 0)
                    .gesture(
                        DragGesture(minimumDistance: 0, coordinateSpace: .global)
                            .onChanged { value in
                                handleUnifiedTouchChanged(value)
                            }
                            .onEnded { value in
                                handleUnifiedTouchEnded(value)
                            }
                    )
            }
        }
        .onChange(of: focusTrigger) { _, newValue in
            if newValue > 0 && !isDisabled {
                isInputFocused = true
            }
        }
        .onChange(of: isInputFocused) { _, focused in
            onFocusChanged?(focused)
        }
        .onChange(of: isVoiceRecording) { _, recording in
            onRecordingStateChanged?(recording)
        }
        .onDisappear {
            holdActivationTask?.cancel()
            voiceStartTask?.cancel()
            if isVoiceRecording {
                speechService.cancelRecording()
                isVoiceRecording = false
            }
            onRecordingStateChanged?(false)
            isTouchPressing = false
        }
        .animation(.spring(response: 0.30, dampingFraction: 0.82), value: isInputFocused)
        .animation(.easeOut(duration: 0.12), value: isTouchPressing)
        .animation(.spring(response: 0.24, dampingFraction: 0.80), value: isVoiceRecording)
        .animation(.easeInOut(duration: 0.16), value: isVoiceCancelling)
        .opacity(isDisabled ? 0.65 : 1.0)
        .zIndex(isVoiceRecording ? 20 : 1)
    }

    // MARK: - Unified Zero-Gap Tap vs Hold Gesture

    private func handleUnifiedTouchChanged(_ value: DragGesture.Value) {
        if isVoiceRecording {
            let globalDeltaY = value.location.y - value.startLocation.y
            let shouldCancel = globalDeltaY < -64
            if shouldCancel != isVoiceCancelling {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                withAnimation(.easeInOut(duration: 0.16)) {
                    isVoiceCancelling = shouldCancel
                }
            }
            return
        }

        // First touch-down frame (0ms): give instant press acknowledgement and schedule fast hold activation
        if !isTouchPressing && !gestureCancelledByHorizontalDrag {
            isTouchPressing = true
            gestureCancelledByHorizontalDrag = false

            holdActivationTask?.cancel()
            holdActivationTask = Task {
                // 130ms cleanly separates a quick tap (to type) from an intentional press-and-hold (to speak),
                // while 0ms visual press response completely eliminates any perceived dead gap.
                try? await Task.sleep(nanoseconds: 130_000_000)
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    if isTouchPressing && !isVoiceRecording && !gestureCancelledByHorizontalDrag {
                        beginVoiceRecording()
                    }
                }
            }
        }

        // If user starts a clear horizontal drag before hold activates (e.g. swiping right for sidebar),
        // cancel the pending voice hold so it never interferes with navigation gestures.
        if !isVoiceRecording && abs(value.translation.width) > 18 && abs(value.translation.width) > abs(value.translation.height) * 1.1 {
            gestureCancelledByHorizontalDrag = true
            isTouchPressing = false
            holdActivationTask?.cancel()
            holdActivationTask = nil
        }
    }

    private func handleUnifiedTouchEnded(_ value: DragGesture.Value) {
        holdActivationTask?.cancel()
        holdActivationTask = nil
        let wasCancelledBySwipe = gestureCancelledByHorizontalDrag
        gestureCancelledByHorizontalDrag = false
        isTouchPressing = false

        if isVoiceRecording {
            finishVoiceRecording()
        } else if !wasCancelledBySwipe {
            // Released before 130ms without dragging away -> treat as a clean tap to open keyboard
            let movedDistance = hypot(value.translation.width, value.translation.height)
            if movedDistance < 16 {
                isInputFocused = true
            }
        }
    }

    // MARK: - Actions

    private func submitTypedText() {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isDisabled else { return }
        text = ""
        isInputFocused = false
        onSubmit(trimmed, false)
    }

    private func beginVoiceRecording() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        withAnimation(.spring(response: 0.24, dampingFraction: 0.80)) {
            isVoiceRecording = true
            isVoiceCancelling = false
        }

        voiceStartTask?.cancel()
        voiceStartTask = Task {
            let started = await speechService.startRecording()
            if !started && !Task.isCancelled {
                await MainActor.run {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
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

        withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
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
                    if let onVoiceTranscriptReady {
                        onVoiceTranscriptReady(finalTranscript)
                    } else {
                        onSubmit(finalTranscript, true)
                    }
                } else {
                    onToastMessage?(speechService.errorMessage ?? "没听清您说什么，可以按住再说一次哦")
                }
            }
        }
    }
}

// MARK: - Animated Audio-Reactive Voice Waveform

struct VoiceWaveformCapsuleView: View {
    var audioLevel: CGFloat = 0.0
    private let barCount = 12

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.06)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            let dynamicBoost = 0.35 + min(1.0, max(0.0, audioLevel)) * 0.85
            HStack(spacing: 4) {
                ForEach(0..<barCount, id: \.self) { index in
                    let wave = abs(sin(t * 5.6 + Double(index) * 0.62))
                    let height = 6 + CGFloat(wave) * 20 * dynamicBoost
                    Capsule()
                        .fill(Color.white.opacity(0.94))
                        .frame(width: 4, height: min(26, height))
                }
            }
        }
    }
}
