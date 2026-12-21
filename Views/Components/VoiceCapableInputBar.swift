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
/// Supports BOTH:
/// 1. Traditional zero-gap Hold-to-Talk on the input capsule
/// 2. Hands-Free Tap-to-Talk ("点一下畅聊") so elders never get finger fatigue while telling long stories!
/// Simultaneously preserves the elder's real `.m4a` voice clip for the keepsake memoir & WeChat video postcard.
struct VoiceCapableInputBar: View {
    @Binding var text: String
    var placeholderFocused: String = "说点什么，聊聊这张照片..."
    var placeholderIdle: String = "按住说话，或点右侧免按畅聊"
    var isDisabled: Bool = false
    var showHandsFreeButton: Bool = true
    var captureOriginalAudio: Bool = true
    var coordinateSpaceName: String? = nil
    var focusTrigger: Int = 0
    var onSubmit: (_ submittedText: String, _ isVoice: Bool) -> Void
    /// Optional hook to present the enlarged voice transcript review popup (legacy text-only signature).
    var onVoiceTranscriptReady: ((String) -> Void)? = nil
    /// Preferred hook receiving both transcript and captured `.m4a` original elder voice clip.
    var onVoiceCaptureReady: ((SpeechCaptureResult) -> Void)? = nil
    var onFocusChanged: ((Bool) -> Void)? = nil
    var onRecordingStateChanged: ((Bool) -> Void)? = nil
    var onToastMessage: ((String) -> Void)? = nil

    @State private var speechService = SpeechRecognizerService()
    @State private var isTouchPressing: Bool = false
    @State private var isVoiceRecording: Bool = false
    @State private var isHandsFreeMode: Bool = false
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

    private var formattedDuration: String {
        let total = Int(speechService.elapsedSeconds)
        let mins = total / 60
        let secs = total % 60
        return String(format: "%d:%02d", mins, secs)
    }

    var body: some View {
        ZStack {
            if isVoiceRecording && isHandsFreeMode {
                handsFreeRecordingBar
                    .transition(.scale(scale: 0.97).combined(with: .opacity))
            } else if isVoiceRecording {
                holdRecordingBar
                    .transition(.scale(scale: 0.97).combined(with: .opacity))
            } else {
                idleOrTypingBar
            }
        }
        .frame(height: 56)
        // Floating live transcription overlay anchored strictly ABOVE the capsule
        .overlay(alignment: .bottom) {
            if isVoiceRecording {
                liveRecordingOverlay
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
        // Unified zero-gap touch overlay ONLY over the text area when keyboard is closed & not in hands-free mode
        // Leaves the right-side Hands-Free Mic button (or Send button) completely unobstructed!
        .overlay(alignment: .leading) {
            if !isInputFocused && !isDisabled && !isHandsFreeMode {
                let trailingClearance: CGFloat = {
                    if isVoiceRecording { return 0 }
                    if hasTypedText { return 58 }
                    if showHandsFreeButton { return 64 }
                    return 0
                }()
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .fill(Color.clear)
                    .contentShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                    .padding(.trailing, trailingClearance)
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
                isHandsFreeMode = false
            }
            onRecordingStateChanged?(false)
            isTouchPressing = false
        }
        .animation(.spring(response: 0.30, dampingFraction: 0.82), value: isInputFocused)
        .animation(.easeOut(duration: 0.12), value: isTouchPressing)
        .animation(.spring(response: 0.24, dampingFraction: 0.80), value: isVoiceRecording)
        .animation(.spring(response: 0.24, dampingFraction: 0.80), value: isHandsFreeMode)
        .animation(.easeInOut(duration: 0.16), value: isVoiceCancelling)
        .opacity(isDisabled ? 0.65 : 1.0)
        .zIndex(isVoiceRecording ? 20 : 1)
    }

    // MARK: - Idle / Typing Bar (With Optional Right-Hand Hands-Free Tap-to-Talk Button)

    private var idleOrTypingBar: some View {
        HStack(spacing: 8) {
            TextField(
                "",
                text: $text,
                prompt: Text(isInputFocused ? placeholderFocused : placeholderIdle)
                    .foregroundStyle(Color.gray.opacity(0.82))
            )
            .focused($isInputFocused)
            .disabled(isDisabled)
            .font(.system(size: 18.5))
            .foregroundStyle(AppTheme.primaryText)
            .tint(AppTheme.accent)
            .submitLabel(.send)
            .onSubmit {
                submitTypedText()
            }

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
            } else if showHandsFreeButton && !isInputFocused && !isDisabled {
                // One-tap Hands-Free Voice Button ("免按畅聊") — no thumb holding required!
                Button {
                    UIApplication.dismissKeyboard()
                    beginVoiceRecording(handsFree: true)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "mic.fill")
                            .font(.system(size: 15, weight: .bold))
                        Text("畅聊")
                            .font(.system(size: 14.5, weight: .bold, design: .rounded))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .frame(height: 38)
                    .background(AppTheme.accentGradient)
                    .clipShape(Capsule())
                    .shadow(color: AppTheme.accent.opacity(0.24), radius: 5, y: 2)
                }
                .buttonStyle(ScalePressButtonStyle())
                .accessibilityLabel("点一下免按畅聊，无需一直按住说话")
            }
        }
        .padding(.leading, 18)
        .padding(.trailing, (showHandsFreeButton && !isInputFocused && !hasTypedText) ? 9 : 14)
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

    // MARK: - Hold-to-Talk Active Bar

    private var holdRecordingBar: some View {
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
        .shadow(color: Color.black.opacity(0.12), radius: 10, x: 0, y: 4)
    }

    // MARK: - Hands-Free Tap-to-Talk Active Bar (Zero Finger Fatigue!)

    private var handsFreeRecordingBar: some View {
        HStack(spacing: 10) {
            Button {
                cancelHandsFreeRecording()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .bold))
                    Text("取消")
                        .font(.system(size: 15.5, weight: .semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 13)
                .frame(height: 40)
                .background(Color.white.opacity(0.20))
                .clipShape(Capsule())
            }
            .buttonStyle(ScalePressButtonStyle())
            .accessibilityLabel("取消畅聊录音")

            HStack(spacing: 8) {
                VoiceWaveformCapsuleView(audioLevel: speechService.audioLevel)
                    .frame(height: 24)
                Text(formattedDuration)
                    .font(.system(size: 14.5, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.92))
            }
            .frame(maxWidth: .infinity)

            Button {
                finishVoiceRecording()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 16, weight: .bold))
                    Text("说完了")
                        .font(.system(size: 16.5, weight: .bold, design: .rounded))
                }
                .foregroundStyle(AppTheme.accent)
                .padding(.horizontal, 15)
                .frame(height: 42)
                .background(Color.white)
                .clipShape(Capsule())
                .shadow(color: Color.black.opacity(0.10), radius: 6, y: 2)
                .scaleEffect(speechService.isSilencePauseSuggested ? 1.05 : 1.0)
                .animation(.easeInOut(duration: 0.6).repeatForever(autoreverses: true), value: speechService.isSilencePauseSuggested)
            }
            .buttonStyle(ScalePressButtonStyle())
            .accessibilityLabel("我说完了，核对并发送")
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity)
        .frame(height: 56)
        .background(AppTheme.accentGradient)
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .shadow(color: AppTheme.accent.opacity(0.26), radius: 12, x: 0, y: 4)
    }

    // MARK: - Live Transcription Bubble Above Capsule

    private var liveRecordingOverlay: some View {
        VStack(spacing: 8) {
            if !isVoiceCancelling {
                let liveText = speechService.recognizedText.trimmingCharacters(in: .whitespacesAndNewlines)
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "waveform")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(AppTheme.accent)
                            .padding(.top, 2)

                        Text(liveText.isEmpty
                             ? (isHandsFreeMode
                                ? "已开启免按畅聊，放轻松慢慢讲，说完点「说完了」..."
                                : "正在听您说，说完松手可核对发送...")
                             : liveText)
                            .font(.system(size: 19, weight: liveText.isEmpty ? .regular : .medium))
                            .foregroundStyle(liveText.isEmpty ? AppTheme.secondaryText : AppTheme.primaryText)
                            .multilineTextAlignment(.leading)
                            .lineLimit(5)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    if isHandsFreeMode && speechService.isSilencePauseSuggested {
                        HStack(spacing: 5) {
                            Image(systemName: "hand.point.down.fill")
                                .font(.system(size: 12.5, weight: .semibold))
                            Text("讲完了就点右下角「说完了」，想接着说也可以继续讲哦")
                                .font(.system(size: 13.5, weight: .semibold))
                        }
                        .foregroundStyle(AppTheme.accent)
                        .padding(.top, 2)
                        .transition(.opacity)
                    }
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

            if !isHandsFreeMode {
                HStack(spacing: 6) {
                    Image(systemName: isVoiceCancelling ? "xmark.circle.fill" : "arrow.up")
                        .font(.system(size: 15, weight: .semibold))
                    Text(isVoiceCancelling ? "松开取消语音输入" : "上滑可取消输入 · 想解放双手可点右侧「畅聊」")
                        .font(.system(size: 14.5, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                .foregroundStyle(isVoiceCancelling ? Color(red: 0.86, green: 0.22, blue: 0.20) : AppTheme.secondaryText)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(AppTheme.cardSurface.opacity(0.95))
                .clipShape(Capsule())
                .shadow(color: AppTheme.primaryText.opacity(0.08), radius: 8, y: 3)
            }
        }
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

        if !isTouchPressing && !gestureCancelledByHorizontalDrag {
            isTouchPressing = true
            gestureCancelledByHorizontalDrag = false

            holdActivationTask?.cancel()
            holdActivationTask = Task {
                try? await Task.sleep(nanoseconds: 130_000_000)
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    if isTouchPressing && !isVoiceRecording && !gestureCancelledByHorizontalDrag {
                        beginVoiceRecording(handsFree: false)
                    }
                }
            }
        }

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

        if isVoiceRecording && !isHandsFreeMode {
            finishVoiceRecording()
        } else if !wasCancelledBySwipe && !isVoiceRecording {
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

    private func beginVoiceRecording(handsFree: Bool) {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        withAnimation(.spring(response: 0.24, dampingFraction: 0.80)) {
            isVoiceRecording = true
            isHandsFreeMode = handsFree
            isVoiceCancelling = false
        }

        voiceStartTask?.cancel()
        voiceStartTask = Task {
            let started = await speechService.startRecording(captureOriginalAudio: captureOriginalAudio)
            if !started && !Task.isCancelled {
                await MainActor.run {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                        isVoiceRecording = false
                        isHandsFreeMode = false
                        isVoiceCancelling = false
                    }
                    if let err = speechService.errorMessage {
                        onToastMessage?(err)
                    }
                }
            }
        }
    }

    private func cancelHandsFreeRecording() {
        UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
        voiceStartTask?.cancel()
        speechService.cancelRecording()
        withAnimation(.spring(response: 0.26, dampingFraction: 0.84)) {
            isVoiceRecording = false
            isHandsFreeMode = false
            isVoiceCancelling = false
        }
    }

    private func finishVoiceRecording() {
        guard isVoiceRecording else { return }
        let cancelled = isVoiceCancelling
        UIImpactFeedbackGenerator(style: cancelled ? .rigid : .light).impactOccurred()

        withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
            isVoiceRecording = false
            isHandsFreeMode = false
            isVoiceCancelling = false
        }

        voiceStartTask?.cancel()
        if cancelled {
            speechService.cancelRecording()
            return
        }

        Task {
            let capture = await speechService.stopRecordingAndCapture()
            await MainActor.run {
                if !capture.transcript.isEmpty {
                    if let onVoiceCaptureReady {
                        onVoiceCaptureReady(capture)
                    } else {
                        if let tempURL = capture.tempAudioURL {
                            try? FileManager.default.removeItem(at: tempURL)
                        }
                        if let onVoiceTranscriptReady {
                            onVoiceTranscriptReady(capture.transcript)
                        } else {
                            onSubmit(capture.transcript, true)
                        }
                    }
                } else {
                    if let tempURL = capture.tempAudioURL {
                        try? FileManager.default.removeItem(at: tempURL)
                    }
                    onToastMessage?(speechService.errorMessage ?? "没听清您说什么，可以再说一次哦")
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
