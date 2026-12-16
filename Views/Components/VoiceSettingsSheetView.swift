import SwiftUI

/// Elderly-friendly voice & tone settings sheet powered by 100% on-device offline Matcha-TTS neural voice.
/// Works instantly anywhere in Mainland China with zero internet dependency, zero timeouts, and natural Mandarin warmth.
struct VoiceSettingsSheetView: View {
    @Environment(\.dismiss) private var dismiss

    private var tts: TextToSpeechService { TextToSpeechService.shared }

    var body: some View {
        NavigationStack {
            ZStack {
                AppTheme.background
                    .ignoresSafeArea()

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 20) {
                        // 1. Auto-Speak Toggle Card
                        autoSpeakCard

                        // 2. Offline Neural Engine Status Banner
                        engineStatusBanner

                        // 3. Curated Warm Offline Neural Voice Styles
                        voiceStylesSection

                        // 4. Fine-Grained Speaking Pace Picker
                        speedPickerCard

                        // 5. Optional System Voice Toggle
                        appleFallbackCard
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 12)
                    .padding(.bottom, 32)
                }
            }
            .navigationTitle("语音播报与音色")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") {
                        tts.stop()
                        dismiss()
                    }
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(AppTheme.accent)
                }
            }
        }
        .onAppear {
            tts.warmUpOfflineEngine()
        }
        .onDisappear {
            if tts.speakingID?.hasPrefix("voice_preview_") == true
                || tts.loadingID?.hasPrefix("voice_preview_") == true {
                tts.stop()
            }
        }
    }

    // MARK: - Sections

    private var autoSpeakCard: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(AppTheme.accentSoftFill)
                    .frame(width: 44, height: 44)
                Image(systemName: tts.isAutoSpeakEnabled ? "speaker.wave.2.fill" : "speaker.slash.fill")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(AppTheme.accent)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text("自动语音播报")
                    .font(.system(size: 18.5, weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.primaryText)
                Text("收到回复后自动在本机柔和朗读给您听")
                    .font(.system(size: 14))
                    .foregroundStyle(AppTheme.secondaryText)
            }

            Spacer()

            Toggle(
                "",
                isOn: Binding(
                    get: { tts.isAutoSpeakEnabled },
                    set: { newValue in
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        tts.setAutoSpeak(newValue)
                    }
                )
            )
            .labelsHidden()
            .tint(AppTheme.accent)
        }
        .padding(16)
        .background(AppTheme.cardSurface)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(AppTheme.cardBorder, lineWidth: 1)
        )
    }

    private var engineStatusBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: tts.isOfflineNeuralReady ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(tts.isOfflineNeuralReady ? Color(red: 0.16, green: 0.62, blue: 0.36) : AppTheme.accent)

            VStack(alignment: .leading, spacing: 2) {
                Text(tts.isOfflineNeuralReady ? "本机离线神经语音已就绪" : "正在准备离线神经语音")
                    .font(.system(size: 15.5, weight: .bold))
                    .foregroundStyle(AppTheme.primaryText)
                Text("纯正中文标贝神经网络女声 · 手机本地秒合成 · 无需联网、不卡顿")
                    .font(.system(size: 13))
                    .foregroundStyle(AppTheme.secondaryText)
            }

            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(
            tts.isOfflineNeuralReady
            ? Color(red: 0.925, green: 0.972, blue: 0.940)
            : Color(red: 1.0, green: 0.965, blue: 0.935)
        )
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(
                    tts.isOfflineNeuralReady
                    ? Color(red: 0.16, green: 0.62, blue: 0.36).opacity(0.24)
                    : AppTheme.accent.opacity(0.28),
                    lineWidth: 1
                )
        )
    }

    private var voiceStylesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(AppTheme.accent)
                    Text("离线温暖人声风格")
                        .font(.system(size: 17.5, weight: .bold, design: .rounded))
                        .foregroundStyle(AppTheme.primaryText)
                }

                Spacer()

                Text("点击立即秒听")
                    .font(.system(size: 13.5))
                    .foregroundStyle(AppTheme.secondaryText)
            }
            .padding(.horizontal, 4)

            VStack(spacing: 10) {
                ForEach(OfflineVoiceStylePreset.presets) { preset in
                    styleRow(preset)
                }
            }
        }
    }

    private func styleRow(_ preset: OfflineVoiceStylePreset) -> some View {
        let previewKey = "voice_preview_\(preset.id)"
        let isSelected = !tts.useSystemAppleVoice && tts.selectedStyleID == preset.id
        let isLoading = tts.loadingID == previewKey
        let isPlaying = tts.speakingID == previewKey

        return HStack(spacing: 12) {
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                tts.setSelectedStyle(preset.id)
                tts.previewStyle(preset)
            } label: {
                HStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(isSelected ? AppTheme.accent : AppTheme.surfaceMuted)
                            .frame(width: 26, height: 26)
                        if isSelected {
                            Image(systemName: "checkmark")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(.white)
                        }
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(preset.displayName)
                                .font(.system(size: 17.5, weight: isSelected ? .bold : .semibold))
                                .foregroundStyle(AppTheme.primaryText)
                                .lineLimit(1)

                            Text(preset.badge)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(AppTheme.accent)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(AppTheme.accentSoftFill)
                                .clipShape(Capsule())
                        }

                        Text(preset.subtitle)
                            .font(.system(size: 13.5))
                            .foregroundStyle(AppTheme.secondaryText)
                            .lineLimit(2)
                    }

                    Spacer(minLength: 6)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                tts.previewStyle(preset)
            } label: {
                HStack(spacing: 4) {
                    if isLoading {
                        ProgressView()
                            .scaleEffect(0.75)
                            .tint(AppTheme.accent)
                    } else {
                        Image(systemName: isPlaying ? "stop.fill" : "play.fill")
                            .font(.system(size: 12, weight: .bold))
                    }
                    Text(isLoading ? "合成中" : (isPlaying ? "停止" : "试听"))
                        .font(.system(size: 14, weight: .semibold))
                }
                .foregroundStyle(isPlaying ? .white : AppTheme.accent)
                .padding(.horizontal, 12)
                .frame(height: 36)
                .background(isPlaying ? AppTheme.accent : AppTheme.accentSoftFill)
                .clipShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
        .background(AppTheme.cardSurface)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(
                    isSelected ? AppTheme.accent.opacity(0.48) : AppTheme.cardBorder,
                    lineWidth: isSelected ? 1.5 : 1
                )
        )
    }

    private var speedPickerCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("微调说话语速")
                .font(.system(size: 17.5, weight: .bold, design: .rounded))
                .foregroundStyle(AppTheme.primaryText)

            HStack(spacing: 10) {
                ForEach(SpeechSpeedPreset.allCases) { preset in
                    let isSelected = tts.speedPreset == preset
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                            tts.setSpeedPreset(preset)
                        }
                        tts.speak(
                            id: "voice_preview_speed_\(preset.rawValue)",
                            text: "您好呀，现在这个语速听起来舒服吗？",
                            overrideSpeed: preset.neuralSpeed,
                            overrideSilenceScale: preset.neuralSilenceScale,
                            forceOfflineNeural: !tts.useSystemAppleVoice
                        )
                    } label: {
                        Text(preset.title)
                            .font(.system(size: 16, weight: isSelected ? .bold : .medium))
                            .foregroundStyle(isSelected ? .white : AppTheme.primaryText)
                            .frame(maxWidth: .infinity)
                            .frame(height: 46)
                            .background(
                                isSelected
                                ? AnyShapeStyle(AppTheme.accentGradient)
                                : AnyShapeStyle(AppTheme.background)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(isSelected ? Color.clear : AppTheme.cardBorder, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(16)
        .background(AppTheme.cardSurface)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(AppTheme.cardBorder, lineWidth: 1)
        )
    }

    private var appleFallbackCard: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("切换回苹果系统默认语音")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(AppTheme.primaryText)
                Text("默认关闭，建议保持使用上方更温暖自然的离线神经语音")
                    .font(.system(size: 13))
                    .foregroundStyle(AppTheme.secondaryText)
                    .lineSpacing(3)
            }

            Spacer()

            Toggle(
                "",
                isOn: Binding(
                    get: { tts.useSystemAppleVoice },
                    set: { newValue in
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        tts.setUseSystemAppleVoice(newValue)
                    }
                )
            )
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
    }
}
