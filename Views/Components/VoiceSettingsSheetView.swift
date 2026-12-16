import SwiftUI

/// Elderly-friendly voice & tone settings sheet.
/// Lets users toggle auto-speak, pick a warm speaking pace, choose/preview installed Apple Mandarin voices,
/// and shows a clear step-by-step guide to download Apple's free Enhanced/Premium natural voices if only compact voices exist.
struct VoiceSettingsSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var voices: [VoiceOption] = []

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

                        // 2. Gentle Speaking Pace Picker
                        speedPickerCard

                        // 3. Friendly Guide to Download Apple's Free Enhanced/Premium Natural Voices
                        if !tts.hasHighQualityVoiceInstalled {
                            enhancedVoiceGuideCard
                        }

                        // 4. Installed Voices List with One-Tap Preview
                        voicesListSection

                        // Subtle always-available tip at bottom even if enhanced voices exist
                        if tts.hasHighQualityVoiceInstalled {
                            Text("提示：如需更多声音，可在手机「设置 → 辅助功能 → 朗读内容 → 声音 → 中文」中免费下载更多优化或超清音色。")
                                .font(.system(size: 13.5))
                                .foregroundStyle(AppTheme.secondaryText)
                                .lineSpacing(4)
                                .padding(.horizontal, 4)
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 12)
                    .padding(.bottom, 32)
                }
            }
            .navigationTitle("语音播报与音色")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        refreshVoices()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(AppTheme.secondaryText)
                    }
                    .accessibilityLabel("刷新已安装音色")
                }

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
            refreshVoices()
        }
        .onDisappear {
            if tts.speakingID?.hasPrefix("voice_preview_") == true {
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
                Text("收到回复后自动柔和朗读给您听")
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

    private var speedPickerCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("说话语速")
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
                        tts.previewVoice(identifier: tts.preferredVoiceIdentifier)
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

    private var enhancedVoiceGuideCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(AppTheme.accent)
                Text("让声音变得像真人一样温暖（免费）")
                    .font(.system(size: 17.5, weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.primaryText)
            }

            Text("当前手机只预装了系统基础语音，听起来会有点像机器。苹果免费提供了非常温柔自然的「优化/超清」中文声音，下载只需十几秒：")
                .font(.system(size: 14.5))
                .foregroundStyle(AppTheme.secondaryText)
                .lineSpacing(4)

            VStack(alignment: .leading, spacing: 6) {
                guideStep(num: "1", text: "打开手机「设置」→「辅助功能」→「朗读内容」")
                guideStep(num: "2", text: "点进「声音」→「中文（中国大陆）」")
                guideStep(num: "3", text: "推荐下载「丽丽（优化）」「婷婷（优化）」或「雨舒」")
                guideStep(num: "4", text: "下载完成后回到本页，点左上角刷新即可选中")
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppTheme.background)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .padding(16)
        .background(Color(red: 1.0, green: 0.975, blue: 0.945))
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(AppTheme.accent.opacity(0.28), lineWidth: 1.2)
        )
    }

    private func guideStep(num: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(num)
                .font(.system(size: 12.5, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .frame(width: 20, height: 20)
                .background(AppTheme.accent)
                .clipShape(Circle())
            Text(text)
                .font(.system(size: 14.5, weight: .medium))
                .foregroundStyle(AppTheme.primaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var voicesListSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("选择说话声音")
                    .font(.system(size: 17.5, weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.primaryText)
                Spacer()
                Text("点击可立即试听")
                    .font(.system(size: 13.5))
                    .foregroundStyle(AppTheme.secondaryText)
            }
            .padding(.horizontal, 4)

            VStack(spacing: 10) {
                // Automatic Smart Selection Option
                voiceRow(
                    id: nil,
                    title: "自动选择最温暖的声音",
                    subtitle: "当前：\(tts.currentActiveVoiceDisplayName)",
                    badge: "智能推荐",
                    isHighQuality: tts.hasHighQualityVoiceInstalled,
                    isSelected: tts.preferredVoiceIdentifier == nil
                )

                ForEach(voices) { option in
                    voiceRow(
                        id: option.id,
                        title: option.displayName,
                        subtitle: option.subtitle,
                        badge: option.qualityBadge,
                        isHighQuality: option.isHighQuality,
                        isSelected: tts.preferredVoiceIdentifier == option.id
                    )
                }
            }
        }
    }

    private func voiceRow(
        id: String?,
        title: String,
        subtitle: String,
        badge: String,
        isHighQuality: Bool,
        isSelected: Bool
    ) -> some View {
        let previewKey = "voice_preview_\(id ?? "auto")"
        let isPreviewing = tts.speakingID == previewKey

        return HStack(spacing: 12) {
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                tts.setPreferredVoice(id)
                tts.previewVoice(identifier: id)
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
                            Text(title)
                                .font(.system(size: 17, weight: isSelected ? .bold : .semibold))
                                .foregroundStyle(AppTheme.primaryText)
                                .lineLimit(1)

                            Text(badge)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(isHighQuality ? AppTheme.accent : AppTheme.secondaryText)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(isHighQuality ? AppTheme.accentSoftFill : AppTheme.surfaceMuted)
                                .clipShape(Capsule())
                        }

                        Text(subtitle)
                            .font(.system(size: 13.5))
                            .foregroundStyle(AppTheme.secondaryText)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 6)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                if isPreviewing {
                    tts.stop()
                } else {
                    tts.previewVoice(identifier: id)
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: isPreviewing ? "stop.fill" : "play.fill")
                        .font(.system(size: 12, weight: .bold))
                    Text(isPreviewing ? "停止" : "试听")
                        .font(.system(size: 14, weight: .semibold))
                }
                .foregroundStyle(isPreviewing ? .white : AppTheme.accent)
                .padding(.horizontal, 12)
                .frame(height: 36)
                .background(isPreviewing ? AppTheme.accent : AppTheme.accentSoftFill)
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
                    isSelected ? AppTheme.accent.opacity(0.45) : AppTheme.cardBorder,
                    lineWidth: isSelected ? 1.5 : 1
                )
        )
    }

    private func refreshVoices() {
        voices = tts.availableMandarinVoices()
    }
}
