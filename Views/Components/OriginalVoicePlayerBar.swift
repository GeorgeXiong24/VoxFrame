import SwiftUI
import AVFoundation
import Observation

/// Plays preserved original elder `.m4a` voice clips sequentially with natural warm pauses between turns.
@Observable
@MainActor
final class OriginalVoiceSequencePlayer: NSObject, AVAudioPlayerDelegate {
    var isPlaying: Bool = false
    var activeClipIndex: Int? = nil
    var currentProgress: Double = 0.0

    private var clips: [ElderVoiceClip] = []
    private var audioPlayer: AVAudioPlayer? = nil
    private var playbackTask: Task<Void, Never>? = nil
    private var progressTask: Task<Void, Never>? = nil
    private var finishContinuation: CheckedContinuation<Bool, Never>? = nil
    private var generation: Int = 0

    func togglePlay(clips: [ElderVoiceClip], startIndex: Int = 0) {
        if isPlaying && startIndex == (activeClipIndex ?? 0) {
            stop()
            return
        }
        play(clips: clips, startingAt: startIndex)
    }

    func play(clips: [ElderVoiceClip], startingAt startIndex: Int = 0) {
        stop()
        let validClips = clips.filter(\.fileExists)
        guard !validClips.isEmpty else { return }

        TextToSpeechService.shared.stop()
        self.clips = validClips
        generation += 1
        let currentGen = generation
        isPlaying = true

        playbackTask = Task { [weak self] in
            guard let self else { return }
            let start = min(max(0, startIndex), validClips.count - 1)
            for idx in start..<validClips.count {
                guard !Task.isCancelled, self.generation == currentGen else { return }
                self.activeClipIndex = idx
                self.currentProgress = 0.0

                let finished = await self.playSingleFile(url: validClips[idx].fileURL, generation: currentGen)
                if !finished || Task.isCancelled || self.generation != currentGen {
                    return
                }

                // Gentle 0.55s breath pause between storytelling clips
                if idx + 1 < validClips.count {
                    try? await Task.sleep(nanoseconds: 550_000_000)
                }
            }

            if self.generation == currentGen {
                self.stop()
            }
        }
    }

    func stop() {
        generation += 1
        playbackTask?.cancel()
        playbackTask = nil
        progressTask?.cancel()
        progressTask = nil

        if let cont = finishContinuation {
            finishContinuation = nil
            cont.resume(returning: false)
        }
        if let player = audioPlayer {
            player.delegate = nil
            player.stop()
            audioPlayer = nil
        }
        isPlaying = false
        activeClipIndex = nil
        currentProgress = 0.0
    }

    private func playSingleFile(url: URL, generation: Int) async -> Bool {
        guard self.generation == generation else { return false }

        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? session.setActive(true)

        do {
            let player = try AVAudioPlayer(contentsOf: url)
            player.delegate = self
            player.volume = 1.0
            player.prepareToPlay()
            self.audioPlayer = player
            startProgressMonitor(player: player, generation: generation)

            return await withCheckedContinuation { continuation in
                if let old = self.finishContinuation {
                    self.finishContinuation = nil
                    old.resume(returning: false)
                }
                self.finishContinuation = continuation
                if !player.play() {
                    self.audioPlayer = nil
                    let c = self.finishContinuation
                    self.finishContinuation = nil
                    c?.resume(returning: false)
                }
            }
        } catch {
            return false
        }
    }

    private func startProgressMonitor(player: AVAudioPlayer, generation: Int) {
        progressTask?.cancel()
        progressTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 80_000_000)
                guard let self, self.generation == generation, let current = self.audioPlayer else { return }
                let duration = max(current.duration, 0.1)
                self.currentProgress = min(1.0, max(0.0, current.currentTime / duration))
            }
        }
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            if self.audioPlayer === player {
                self.audioPlayer = nil
                self.progressTask?.cancel()
                self.currentProgress = 1.0
                if let cont = self.finishContinuation {
                    self.finishContinuation = nil
                    cont.resume(returning: flag)
                }
            }
        }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        Task { @MainActor in
            if self.audioPlayer === player {
                self.audioPlayer = nil
                self.progressTask?.cancel()
                if let cont = self.finishContinuation {
                    self.finishContinuation = nil
                    cont.resume(returning: false)
                }
            }
        }
    }
}

/// Keepsake phonograph card embedded inside DiaryDetailView so elders and family can hear
/// the elder's authentic voice & hometown accent telling this story.
struct OriginalVoicePlayerBar: View {
    let clips: [ElderVoiceClip]
    @State private var player = OriginalVoiceSequencePlayer()
    private var fontSettings: AppFontSettings { AppFontSettings.shared }

    private var totalDurationText: String {
        let total = Int(clips.reduce(0) { $0 + max(1.0, $1.durationSeconds) }.rounded())
        let mins = total / 60
        let secs = total % 60
        if AppLanguageSettings.shared.isEnglish {
            return mins > 0 ? "\(mins)m \(secs)s" : "\(secs)s"
        }
        return mins > 0 ? "\(mins)分\(secs)秒" : "\(secs)秒"
    }

    var body: some View {
        let validClips = clips.filter(\.fileExists)
        if !validClips.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    Button {
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        if player.isPlaying {
                            player.stop()
                        } else {
                            player.play(clips: validClips, startingAt: 0)
                        }
                    } label: {
                        ZStack {
                            Circle()
                                .fill(AppTheme.accentGradient)
                                .frame(width: 48, height: 48)
                                .shadow(color: AppTheme.accent.opacity(0.28), radius: 8, y: 3)
                            Image(systemName: player.isPlaying ? "stop.fill" : "play.fill")
                                .font(.system(size: 18, weight: .bold))
                                .foregroundStyle(.white)
                                .offset(x: player.isPlaying ? 0 : 1.5)
                        }
                    }
                    .buttonStyle(ScalePressButtonStyle())
                    .accessibilityLabel(player.isPlaying
                                        ? L("停止播放长辈原声", "Stop original voice playback")
                                        : L("播放长辈真实原声回忆", "Play original voice recording"))

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Image(systemName: "waveform.circle.fill")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(AppTheme.accent)
                            Text(L("岁月原声 · 听我亲口讲", "Original Voice · Hear My Story"))
                                .font(.system(size: fontSettings.scaled(16.5), weight: .bold, design: .rounded))
                                .foregroundStyle(AppTheme.primaryText)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Text(L(
                            "保留了您当时讲述的 \(validClips.count) 段真实原声（共约 \(totalDurationText)）",
                            validClips.count == 1
                                ? "1 original voice clip preserved (approx. \(totalDurationText))"
                                : "\(validClips.count) original voice clips preserved (approx. \(totalDurationText))"
                        ))
                            .font(.system(size: fontSettings.scaled(13)))
                            .foregroundStyle(AppTheme.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Spacer(minLength: 4)
                }

                if player.isPlaying,
                   let idx = player.activeClipIndex,
                   idx < validClips.count {
                    let currentClip = validClips[idx]
                    VStack(alignment: .leading, spacing: 8) {
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule()
                                    .fill(AppTheme.accent.opacity(0.16))
                                Capsule()
                                    .fill(AppTheme.accent)
                                    .frame(width: max(8, geo.size.width * player.currentProgress))
                            }
                        }
                        .frame(height: 5)

                        Text("“\(currentClip.transcript)”")
                            .font(.system(size: fontSettings.scaled(16), weight: .medium, design: .rounded))
                            .foregroundStyle(AppTheme.primaryText)
                            .lineSpacing(5)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(12)
                    .background(AppTheme.cardSurface.opacity(0.92))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }

                if validClips.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(Array(validClips.enumerated()), id: \.element.id) { idx, clip in
                                let isCurrent = player.isPlaying && player.activeClipIndex == idx
                                Button {
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    player.togglePlay(clips: validClips, startIndex: idx)
                                } label: {
                                    HStack(spacing: 5) {
                                        Image(systemName: isCurrent ? "speaker.wave.2.fill" : "play.circle")
                                            .font(.system(size: 12.5, weight: .semibold))
                                        Text(L(
                                            "第 \(idx + 1) 段 · \(Int(max(1, clip.durationSeconds.rounded())))秒",
                                            "Clip \(idx + 1) · \(Int(max(1, clip.durationSeconds.rounded())))s"
                                        ))
                                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                                    }
                                    .foregroundStyle(isCurrent ? .white : AppTheme.accent)
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 6)
                                    .background(isCurrent ? AppTheme.accent : AppTheme.cardSurface)
                                    .clipShape(Capsule())
                                    .overlay(
                                        Capsule().strokeBorder(AppTheme.accent.opacity(0.28), lineWidth: 0.9)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(red: 0.996, green: 0.968, blue: 0.938))
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(AppTheme.accent.opacity(0.26), lineWidth: 1)
            )
            .onDisappear {
                player.stop()
            }
        }
    }
}
