import SwiftUI

/// Elderly-friendly settings sheet (Language, Font Size, Voice & Audio, Account).
struct VoiceSettingsSheetView: View {
    @Environment(\.dismiss) private var dismiss

    var userName: String? = nil
    var onLogout: (() -> Void)? = nil

    @State private var showLogoutConfirm = false

    private var tts: TextToSpeechService { TextToSpeechService.shared }
    private var fontSettings: AppFontSettings { AppFontSettings.shared }
    private var languageSettings: AppLanguageSettings { AppLanguageSettings.shared }

    var body: some View {
        NavigationStack {
            ZStack {
                AppTheme.background
                    .ignoresSafeArea()

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 20) {
                        // 0. Language Picker Card (中文 / English)
                        languagePickerCard

                        // 1. Font Size Slider Card (Smaller / Default / Larger)
                        fontSizeSliderCard

                        // 2. Auto-Speak Toggle Card
                        autoSpeakCard

                        // 3. Voice Engine Status Banner
                        engineStatusBanner

                        // 4. Offline Neural Voice Styles (shown for Chinese mode or when Kokoro multi-lang is bundled)
                        if !languageSettings.isEnglish || OfflineNeuralTTSEngine.isKokoroBundled {
                            voiceStylesSection
                        }

                        // 5. Fine-Grained Speaking Pace Picker
                        speedPickerCard

                        // 6. Optional System Voice Toggle (Chinese mode only; English already uses on-device Apple English voice)
                        if !languageSettings.isEnglish {
                            appleFallbackCard
                        }

                        // 7. Account Logout Card
                        if onLogout != nil {
                            logoutCard
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 12)
                    .padding(.bottom, 32)
                }
            }
            .navigationTitle(L("设置", "Settings"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text(L("设置", "Settings"))
                        .font(.system(size: fontSettings.scaled(17, maxScale: 1.35), weight: .bold, design: .rounded))
                        .foregroundStyle(AppTheme.primaryText)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(L("完成", "Done")) {
                        tts.stop()
                        dismiss()
                    }
                    .font(.system(size: fontSettings.scaled(17, maxScale: 1.35), weight: .semibold))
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
        .alert(L("确认退出登录", "Sign Out?"), isPresented: $showLogoutConfirm) {
            Button(L("取消", "Cancel"), role: .cancel) {}
            Button(L("退出登录", "Sign Out"), role: .destructive) {
                tts.stop()
                dismiss()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
                    onLogout?()
                }
            }
        } message: {
            Text(L(
                "退出后将返回登录页面，您的回忆日记和历史对话仍会安全保存在本机，随时可以重新进入查看。",
                "You will return to the sign-in screen. Your saved diaries and chat history remain safely stored on this device."
            ))
        }
    }

    // MARK: - Sections

    private var languagePickerCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(AppTheme.accentSoftFill)
                        .frame(width: 42, height: 42)
                    Image(systemName: "globe")
                        .font(.system(size: fontSettings.scaled(19, maxScale: 1.25), weight: .semibold))
                        .foregroundStyle(AppTheme.accent)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(L("语言", "Language"))
                        .font(.system(size: fontSettings.scaled(18.5), weight: .bold, design: .rounded))
                        .foregroundStyle(AppTheme.primaryText)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(L("选择应用显示语言（中文 / English）", "Choose app display language (中文 / English)"))
                        .font(.system(size: fontSettings.scaled(14)))
                        .foregroundStyle(AppTheme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 4)
            }

            if fontSettings.scale >= 1.35 {
                VStack(spacing: 10) {
                    ForEach(AppLanguage.allCases) { lang in
                        languageOptionButton(lang)
                    }
                }
            } else {
                HStack(spacing: 10) {
                    ForEach(AppLanguage.allCases) { lang in
                        languageOptionButton(lang)
                    }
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

    private func languageOptionButton(_ lang: AppLanguage) -> some View {
        let isSelected = languageSettings.language == lang
        return Button {
            guard languageSettings.language != lang else { return }
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                languageSettings.setLanguage(lang)
            }
        } label: {
            HStack(spacing: 7) {
                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: fontSettings.scaled(15, maxScale: 1.25), weight: .bold))
                }
                Text(lang.nativeDisplayName)
                    .font(.system(size: fontSettings.scaled(16.5), weight: isSelected ? .bold : .medium, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .foregroundStyle(isSelected ? .white : AppTheme.primaryText)
            .padding(.horizontal, 12)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 48)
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

    private var fontSizeSliderCard: some View {
        let pct = Int((fontSettings.scale * 100).rounded())
        return VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(AppTheme.accentSoftFill)
                            .frame(width: 42, height: 42)
                        Image(systemName: "textformat.size")
                            .font(.system(size: fontSettings.scaled(19, maxScale: 1.25), weight: .semibold))
                            .foregroundStyle(AppTheme.accent)
                    }

                    Text(L("文字大小", "Text Size"))
                        .font(.system(size: fontSettings.scaled(18.5), weight: .bold, design: .rounded))
                        .foregroundStyle(AppTheme.primaryText)
                        .fixedSize(horizontal: false, vertical: true)

                    Spacer(minLength: 6)

                    if !fontSettings.isDefault {
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                                fontSettings.resetToDefault()
                            }
                        } label: {
                            Text(L("恢复默认", "Reset"))
                                .font(.system(size: fontSettings.scaled(13.5, maxScale: 1.35), weight: .semibold))
                                .foregroundStyle(AppTheme.accent)
                                .lineLimit(1)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(AppTheme.accentSoftFill)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .fixedSize(horizontal: true, vertical: false)
                    } else {
                        Text(L("默认大小", "Default"))
                            .font(.system(size: fontSettings.scaled(13, maxScale: 1.35), weight: .semibold))
                            .foregroundStyle(AppTheme.secondaryText)
                            .lineLimit(1)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(AppTheme.surfaceMuted)
                            .clipShape(Capsule())
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }

                Text(L("当前：\(fontSettings.sizeLabel)（\(pct)%）", "Current: \(fontSettings.sizeLabel) (\(pct)%)"))
                    .font(.system(size: fontSettings.scaled(14)))
                    .foregroundStyle(AppTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            // Smooth horizontal slider with A / A endpoints
            VStack(spacing: 6) {
                HStack(spacing: 12) {
                    Text("A")
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(AppTheme.secondaryText)

                    Slider(
                        value: Binding(
                            get: { fontSettings.scale },
                            set: { newValue in
                                // Snap gently to 1.00 when very close to default
                                let snapped = abs(newValue - 1.0) < 0.02 ? 1.0 : newValue
                                fontSettings.scale = snapped
                            }
                        ),
                        in: AppFontSettings.minScale...AppFontSettings.maxScale,
                        step: 0.05
                    )
                    .tint(AppTheme.accent)

                    Text("A")
                        .font(.system(size: 27, weight: .bold, design: .rounded))
                        .foregroundStyle(AppTheme.primaryText)
                }

                HStack(spacing: 4) {
                    Text(L("偏小", "Small"))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Spacer(minLength: 4)
                    Text(L("默认", "Default"))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .foregroundStyle(fontSettings.isDefault ? AppTheme.accent : AppTheme.secondaryText)
                        .fontWeight(fontSettings.isDefault ? .semibold : .regular)
                    Spacer(minLength: 4)
                    Text(L("大号", "Large"))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Spacer(minLength: 4)
                    Text(L("特大", "XL"))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .foregroundStyle(fontSettings.scale >= 1.40 ? AppTheme.accent : AppTheme.secondaryText)
                        .fontWeight(fontSettings.scale >= 1.40 ? .semibold : .regular)
                }
                .font(.system(size: fontSettings.scaled(13, maxScale: 1.35)))
                .foregroundStyle(AppTheme.secondaryText)
                .padding(.horizontal, 18)
            }

            // Live preview box so elders immediately feel the new font size
            Text(L(
                "您好呀，左右拖动滑块就能调整聊天、日记和设置里的文字大小，让阅读更轻松舒心。",
                "Hello! Drag the slider to adjust text size across chats, diaries, and settings for comfortable reading."
            ))
                .font(.system(size: fontSettings.scaled(18), weight: .regular))
                .foregroundStyle(AppTheme.primaryText)
                .lineSpacing(fontSettings.scaled(6, maxScale: 1.35))
                .fixedSize(horizontal: false, vertical: true)
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(AppTheme.background)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(AppTheme.subtleBorder, lineWidth: 1)
                )
        }
        .padding(16)
        .background(AppTheme.cardSurface)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(AppTheme.cardBorder, lineWidth: 1)
        )
    }

    private var autoSpeakCard: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(AppTheme.accentSoftFill)
                    .frame(width: 44, height: 44)
                Image(systemName: tts.isAutoSpeakEnabled ? "speaker.wave.2.fill" : "speaker.slash.fill")
                    .font(.system(size: fontSettings.scaled(19, maxScale: 1.25), weight: .semibold))
                    .foregroundStyle(AppTheme.accent)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(L("自动语音播报", "Auto Read Aloud"))
                    .font(.system(size: fontSettings.scaled(18.5), weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.primaryText)
                    .fixedSize(horizontal: false, vertical: true)
                Text(L("收到回复后自动在本机柔和朗读给您听", "Automatically read replies aloud gently on this device"))
                    .font(.system(size: fontSettings.scaled(14)))
                    .foregroundStyle(AppTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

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
        let isReady = languageSettings.isEnglish ? true : tts.isOfflineNeuralReady
        return HStack(alignment: .top, spacing: 10) {
            Image(systemName: isReady ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                .font(.system(size: fontSettings.scaled(18, maxScale: 1.25), weight: .semibold))
                .foregroundStyle(isReady ? Color(red: 0.16, green: 0.62, blue: 0.36) : AppTheme.accent)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 4) {
                if languageSettings.isEnglish {
                    Text("On-Device English Voice Ready")
                        .font(.system(size: fontSettings.scaled(15.5), weight: .bold))
                        .foregroundStyle(AppTheme.primaryText)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Using Apple's natural on-device English voice · Works offline with instant playback")
                        .font(.system(size: fontSettings.scaled(13.5)))
                        .foregroundStyle(AppTheme.secondaryText)
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text(tts.isOfflineNeuralReady ? "本机离线神经语音已就绪" : "正在准备离线神经语音")
                        .font(.system(size: fontSettings.scaled(15.5), weight: .bold))
                        .foregroundStyle(AppTheme.primaryText)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(OfflineNeuralTTSEngine.isKokoroBundled
                         ? "已加载多音色离线神经网络语音（含女声/男声）· 无需联网、分段秒出声"
                         : "已加载标贝离线神经女声 · 手机本地分段秒出声 · 无需联网、不卡顿")
                        .font(.system(size: fontSettings.scaled(13.5)))
                        .foregroundStyle(AppTheme.secondaryText)
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Spacer(minLength: 4)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(
            isReady
            ? Color(red: 0.925, green: 0.972, blue: 0.940)
            : Color(red: 1.0, green: 0.965, blue: 0.935)
        )
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(
                    isReady
                    ? Color(red: 0.16, green: 0.62, blue: 0.36).opacity(0.24)
                    : AppTheme.accent.opacity(0.28),
                    lineWidth: 1
                )
        )
    }

    private var voiceStylesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles")
                        .font(.system(size: fontSettings.scaled(15, maxScale: 1.25), weight: .bold))
                        .foregroundStyle(AppTheme.accent)
                    Text(L("离线神经音色", "Offline Neural Voices"))
                        .font(.system(size: fontSettings.scaled(17.5), weight: .bold, design: .rounded))
                        .foregroundStyle(AppTheme.primaryText)
                }

                Spacer(minLength: 8)

                Text(L("点击立即试听", "Tap to preview"))
                    .font(.system(size: fontSettings.scaled(13.5)))
                    .foregroundStyle(AppTheme.secondaryText)
                    .lineLimit(1)
            }
            .padding(.horizontal, 4)

            VStack(spacing: 10) {
                ForEach(OfflineVoiceStylePreset.availablePresets) { preset in
                    styleRow(preset)
                }
            }

            if !OfflineNeuralTTSEngine.isKokoroBundled {
                Text(L(
                    "说明：当前安装包内仅内置了「标贝温柔女声」单音色模型，如需更多男女声离线音色，可在电脑端将 Kokoro 多音色语音包放入 TTSModels 文件夹后重新安装即可自动解锁。",
                    "Note: Only the warm female offline voice model is bundled. Add the Kokoro multi-voice pack to TTSModels and reinstall to unlock additional voices."
                ))
                    .font(.system(size: fontSettings.scaled(13)))
                    .foregroundStyle(AppTheme.secondaryText)
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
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
                HStack(alignment: .top, spacing: 12) {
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
                    .padding(.top, 3)

                    VStack(alignment: .leading, spacing: 5) {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 6) {
                                Text(preset.displayName)
                                    .font(.system(size: fontSettings.scaled(17.5), weight: isSelected ? .bold : .semibold))
                                    .foregroundStyle(AppTheme.primaryText)
                                    .fixedSize(horizontal: true, vertical: false)

                                presetBadge(preset.badge)
                            }

                            VStack(alignment: .leading, spacing: 4) {
                                Text(preset.displayName)
                                    .font(.system(size: fontSettings.scaled(17.5), weight: isSelected ? .bold : .semibold))
                                    .foregroundStyle(AppTheme.primaryText)
                                    .fixedSize(horizontal: false, vertical: true)

                                presetBadge(preset.badge)
                            }
                        }

                        Text(preset.subtitle)
                            .font(.system(size: fontSettings.scaled(13.5)))
                            .foregroundStyle(AppTheme.secondaryText)
                            .lineSpacing(3)
                            .fixedSize(horizontal: false, vertical: true)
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
                HStack(spacing: 5) {
                    if isLoading {
                        ProgressView()
                            .scaleEffect(0.75)
                            .tint(AppTheme.accent)
                    } else {
                        Image(systemName: isPlaying ? "stop.fill" : "play.fill")
                            .font(.system(size: fontSettings.scaled(12, maxScale: 1.3), weight: .bold))
                    }
                    Text(isLoading ? L("合成中", "Loading") : (isPlaying ? L("停止", "Stop") : L("试听", "Play")))
                        .font(.system(size: fontSettings.scaled(14, maxScale: 1.35), weight: .semibold))
                        .lineLimit(1)
                }
                .foregroundStyle(isPlaying ? .white : AppTheme.accent)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .frame(minHeight: 36)
                .background(isPlaying ? AppTheme.accent : AppTheme.accentSoftFill)
                .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            .fixedSize(horizontal: true, vertical: false)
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

    private func presetBadge(_ title: String) -> some View {
        Text(title)
            .font(.system(size: fontSettings.scaled(12, maxScale: 1.35), weight: .semibold))
            .foregroundStyle(AppTheme.accent)
            .lineLimit(1)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(AppTheme.accentSoftFill)
            .clipShape(Capsule())
            .fixedSize(horizontal: true, vertical: false)
    }

    private var speedPickerCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L("微调说话语速", "Speaking Pace"))
                .font(.system(size: fontSettings.scaled(17.5), weight: .bold, design: .rounded))
                .foregroundStyle(AppTheme.primaryText)

            if fontSettings.scale >= 1.30 {
                VStack(spacing: 10) {
                    ForEach(SpeechSpeedPreset.allCases) { preset in
                        speedPresetButton(preset)
                    }
                }
            } else {
                HStack(spacing: 10) {
                    ForEach(SpeechSpeedPreset.allCases) { preset in
                        speedPresetButton(preset)
                    }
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

    private func speedPresetButton(_ preset: SpeechSpeedPreset) -> some View {
        let isSelected = tts.speedPreset == preset
        return Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                tts.setSpeedPreset(preset)
            }
            tts.speak(
                id: "voice_preview_speed_\(preset.rawValue)",
                text: L(
                    "您好呀，现在这个语速听起来舒服吗？",
                    "Hello there! Does this speaking pace sound comfortable to you?"
                ),
                overrideSpeed: preset.neuralSpeed,
                overrideSilenceScale: preset.neuralSilenceScale,
                forceOfflineNeural: !languageSettings.isEnglish && !tts.useSystemAppleVoice
            )
        } label: {
            Text(preset.title)
                .font(.system(size: fontSettings.scaled(16), weight: isSelected ? .bold : .medium))
                .foregroundStyle(isSelected ? .white : AppTheme.primaryText)
                .lineLimit(1)
                .minimumScaleFactor(0.80)
                .padding(.horizontal, 10)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, minHeight: 46)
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

    private var appleFallbackCard: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(L("切换回苹果系统默认语音", "Use Apple System Voice"))
                    .font(.system(size: fontSettings.scaled(16), weight: .semibold))
                    .foregroundStyle(AppTheme.primaryText)
                    .fixedSize(horizontal: false, vertical: true)
                Text(L("默认关闭，建议保持使用上方更温暖自然的离线神经语音", "Off by default. We recommend keeping the warmer offline neural voice above."))
                    .font(.system(size: fontSettings.scaled(13.5)))
                    .foregroundStyle(AppTheme.secondaryText)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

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

    private var logoutCard: some View {
        Button {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            showLogoutConfirm = true
        } label: {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.red.opacity(0.10))
                        .frame(width: 44, height: 44)
                    Image(systemName: "rectangle.portrait.and.arrow.right")
                        .font(.system(size: fontSettings.scaled(19, maxScale: 1.25), weight: .semibold))
                        .foregroundStyle(Color(red: 0.80, green: 0.22, blue: 0.20))
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(L("退出登录", "Sign Out"))
                        .font(.system(size: fontSettings.scaled(18), weight: .bold, design: .rounded))
                        .foregroundStyle(Color(red: 0.80, green: 0.22, blue: 0.20))
                        .fixedSize(horizontal: false, vertical: true)

                    Text(
                        userName.map {
                            L("当前登录：\($0) · 日记与对话仍保留在本机", "Signed in as \($0) · Your diaries & chats stay on this device")
                        }
                        ?? L("返回登录页，回忆日记和历史对话仍会保留在本机", "Return to sign-in. Your diaries and chats stay on this device.")
                    )
                    .font(.system(size: fontSettings.scaled(13.5)))
                    .foregroundStyle(AppTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 8)

                Image(systemName: "chevron.right")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(AppTheme.secondaryText.opacity(0.55))
            }
            .padding(16)
            .background(AppTheme.cardSurface)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(Color.red.opacity(0.18), lineWidth: 1)
            )
        }
        .buttonStyle(ScalePressButtonStyle())
    }
}
