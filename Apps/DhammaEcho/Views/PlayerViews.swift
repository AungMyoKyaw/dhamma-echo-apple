import AVKit
import DhammaCore
import SwiftUI

#if os(macOS)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif

// MARK: - AirPlay Route Picker Wrapper

struct AirPlayRoutePickerView: View {
    var body: some View {
        AirPlayPickerRepresentable()
            .frame(width: 26, height: 26)
    }
}

#if os(macOS)
private struct AirPlayPickerRepresentable: NSViewRepresentable {
    func makeNSView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.isRoutePickerButtonBordered = false
        return picker
    }

    func updateNSView(_ nsView: AVRoutePickerView, context: Context) {}
}
#elseif os(iOS)
private struct AirPlayPickerRepresentable: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.prioritizesVideoDevices = false
        return picker
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}
#endif

// MARK: - macOS Persistent Bottom Player Bar

#if os(macOS)
struct MacPlayerBarView: View {
    @Bindable var model: AppModel
    @State private var isScrubbing = false
    @State private var scrubPosition: Double = 0
    @State private var showRemainingTime = false

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = BaganTheme.palette(for: colorScheme)
        let playback = model.playback

        HStack(spacing: 20) {
            trackInfo(palette: palette)
                .frame(minWidth: 230, maxWidth: 310, alignment: .leading)

            Spacer(minLength: 8)

            VStack(spacing: 6) {
                transportButtons(palette: palette)
                scrubberRow(palette: palette)
            }
            .frame(minWidth: 300, maxWidth: 480)

            Spacer(minLength: 8)

            rightControls(palette: palette)
                .frame(minWidth: 250, alignment: .trailing)
        }
        .padding(.horizontal, 18)
        .frame(height: 86)
        .background(palette.surface)
        .overlay(alignment: .top) {
            Rectangle().fill(palette.rule).frame(height: 1)
        }
        .onAppear { scrubPosition = playback.currentTime }
        .onChange(of: playback.currentTime) { _, newTime in
            if !isScrubbing { scrubPosition = newTime }
        }
    }

    @ViewBuilder
    private func trackInfo(palette: BaganTheme.Palette) -> some View {
        if let talk = model.playback.currentTalk {
            HStack(spacing: 11) {
                Button {
                    if talk.isVideo { model.isVideoPresented = true } else { model.isNowPlayingPresented = true }
                } label: {
                    HStack(spacing: 11) {
                        if let teacherId = talk.teacherId {
                            TeacherAvatarView(
                                teacherId: teacherId,
                                teacherName: talk.teacherName,
                                size: 44,
                                isFeatured: FeaturedTeachers.isFeatured(teacherId)
                            )
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            Text(talk.displayTitle)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(palette.ink)
                                .lineLimit(1)
                            if let error = model.playback.errorMessage {
                                HStack(spacing: 6) {
                                    Text(error)
                                        .font(.caption2)
                                        .foregroundStyle(palette.danger)
                                        .lineLimit(1)
                                    Button("Retry") { model.playback.retryCurrentTalk() }
                                        .font(.caption2.weight(.semibold))
                                        .buttonStyle(.borderless)
                                        .tint(palette.lacquer)
                                }
                            } else {
                                Text(talk.teacherName)
                                    .font(.caption)
                                    .foregroundStyle(palette.inkMuted)
                                    .lineLimit(1)
                            }
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("\(talk.displayTitle) — \(talk.teacherName)")

                Button {
                    model.toggleFavorite(talkId: talk.id)
                } label: {
                    Image(systemName: model.isFavorite(talk.id) ? "heart.fill" : "heart")
                        .font(.system(size: 14))
                        .foregroundStyle(model.isFavorite(talk.id) ? palette.lacquer : palette.inkSubtle)
                        .frame(width: 30, height: 30)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(model.isFavorite(talk.id) ? "Remove from Favorites" : "Save to Favorites")
            }
        } else {
            HStack(spacing: 10) {
                Image(systemName: "waveform")
                    .font(.subheadline)
                    .foregroundStyle(palette.inkSubtle)
                    .frame(width: 36, height: 36)
                    .background(palette.surfaceSoft, in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text("Listening room idle")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(palette.inkMuted)
                    Button("Press ⌘K to pick a talk") {
                        model.isQuickJumpPresented = true
                    }
                    .font(.caption)
                    .foregroundStyle(palette.lacquer)
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func transportButtons(palette: BaganTheme.Palette) -> some View {
        let playback = model.playback
        return HStack(spacing: 18) {
            Button {
                model.updateSettings { $0.repeatMode = $0.repeatMode.next }
            } label: {
                Image(systemName: playback.repeatMode.systemImage)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(playback.repeatMode == .off ? palette.inkSubtle : palette.lacquer)
                    .frame(width: 26, height: 26)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(playback.repeatMode.label)

            Button { playback.skip(by: -15) } label: {
                Image(systemName: "gobackward.15")
                    .font(.system(size: 15, weight: .medium))
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(playback.currentTalk == nil)
            .help("Skip Backward 15s (⌘←)")

            Button { playback.togglePlayPause() } label: {
                ZStack {
                    Circle()
                        .fill(playback.currentTalk == nil ? palette.surfaceSoft : palette.lacquer)
                        .frame(width: 36, height: 36)
                    if playback.isBuffering {
                        ProgressView()
                            .controlSize(.small)
                            .tint(palette.onLacquer)
                    } else {
                        Image(systemName: playback.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(playback.currentTalk == nil ? palette.inkSubtle : palette.onLacquer)
                            .offset(x: playback.isPlaying ? 0 : 1)
                    }
                }
            }
            .buttonStyle(.plain)
            .disabled(playback.currentTalk == nil)
            .help(playback.isPlaying ? "Pause (Space)" : "Play (Space)")

            Button { playback.skip(by: 15) } label: {
                Image(systemName: "goforward.15")
                    .font(.system(size: 15, weight: .medium))
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(playback.currentTalk == nil)
            .help("Skip Forward 15s (⌘→)")

            Button { Task { await model.advanceToNextInQueue() } } label: {
                Image(systemName: "forward.end.fill")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(model.queueTalks.isEmpty ? palette.inkSubtle.opacity(0.45) : palette.ink)
                    .frame(width: 26, height: 26)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(model.queueTalks.isEmpty)
            .help("Next in Queue")
        }
        .foregroundStyle(playback.currentTalk == nil ? palette.inkSubtle : palette.ink)
    }

    private func scrubberRow(palette: BaganTheme.Palette) -> some View {
        let playback = model.playback
        let displayedTime = isScrubbing ? scrubPosition : playback.currentTime
        let remaining = max(0, playback.duration - displayedTime)

        return HStack(spacing: 10) {
            Text(DhammaFormatting.formatDuration(displayedTime))
                .font(.caption2.monospacedDigit())
                .foregroundStyle(palette.inkSubtle)
                .frame(width: 46, alignment: .trailing)

            BaganScrubber(
                value: $scrubPosition,
                range: 0...max(playback.duration, 1),
                isDisabled: playback.duration <= 0,
                trackHeight: 4,
                thumbSize: 11,
                accessibilityLabelText: "Playback position"
            ) { editing in
                isScrubbing = editing
                if !editing {
                    playback.seek(to: scrubPosition)
                }
            }

            Button {
                showRemainingTime.toggle()
            } label: {
                Text(showRemainingTime && playback.duration > 0
                    ? "-\(DhammaFormatting.formatDuration(remaining))"
                    : DhammaFormatting.formatDuration(playback.duration))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(palette.inkSubtle)
                    .frame(width: 50, alignment: .leading)
            }
            .buttonStyle(.plain)
            .help("Toggle remaining time")
        }
    }

    private func rightControls(palette: BaganTheme.Palette) -> some View {
        let playback = model.playback
        return HStack(spacing: 10) {
            speedAndSleepControls(palette: palette)
            volumeControl(palette: palette)
            AirPlayRoutePickerView()

            if playback.currentTalk?.isVideo == true {
                Button { model.isVideoPresented = true } label: {
                    Image(systemName: "play.rectangle")
                        .font(.system(size: 14))
                        .foregroundStyle(palette.lacquer)
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(.plain)
                .help("Open Video Player")
            }

            Button { model.isQueuePresented.toggle() } label: {
                HStack(spacing: 4) {
                    Image(systemName: "list.bullet").font(.system(size: 14))
                    if !model.queueTalks.isEmpty {
                        Text("\(model.queueTalks.count)")
                            .font(.caption2.weight(.semibold).monospacedDigit())
                    }
                }
                .foregroundStyle(model.isQueuePresented || !model.queueTalks.isEmpty ? palette.lacquer : palette.inkMuted)
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .background(
                    model.isQueuePresented ? palette.lacquerSoft : Color.clear,
                    in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                )
            }
            .buttonStyle(.plain)
            .help("Up Next Queue (⌘U)")
        }
    }

    private func speedAndSleepControls(palette: BaganTheme.Palette) -> some View {
        let playback = model.playback
        return HStack(spacing: 10) {
            Menu {
                ForEach(PlaybackSettings.validRates, id: \.self) { rate in
                    Button(DhammaFormatting.formatRate(rate)) {
                        model.updateSettings { $0.playbackRate = rate }
                    }
                }
            } label: {
                Text(DhammaFormatting.formatRate(playback.playbackRate))
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(abs(playback.playbackRate - 1.0) > 0.01 ? palette.lacquer : palette.inkMuted)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Playback Speed")

            Menu {
                ForEach(SleepTimerOption.presets) { option in
                    Button(option.label) {
                        playback.setSleepTimer(option)
                    }
                }
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: playback.sleepTimerOption == .off ? "moon" : "moon.fill")
                        .font(.system(size: 13))
                    if let remaining = playback.sleepTimerRemaining {
                        Text(DhammaFormatting.formatDuration(remaining))
                            .font(.caption2.weight(.semibold).monospacedDigit())
                    }
                }
                .foregroundStyle(playback.sleepTimerOption == .off ? palette.inkMuted : palette.lacquer)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Sleep Timer")
        }
    }

    private func volumeControl(palette: BaganTheme.Palette) -> some View {
        let playback = model.playback
        return HStack(spacing: 6) {
            Button {
                model.updateSettings { $0.muted.toggle() }
            } label: {
                Image(systemName: volumeIconName(playback: playback))
                    .font(.system(size: 13))
                    .foregroundStyle(palette.inkMuted)
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.plain)
            .help(playback.isMuted ? "Unmute" : "Mute")

            BaganScrubber(
                value: Binding(
                    get: { Double(playback.isMuted ? 0 : playback.volume) },
                    set: { val in
                        playback.setVolume(Float(val))
                    }
                ),
                range: 0...1,
                trackHeight: 4,
                thumbSize: 10,
                accessibilityLabelText: "Volume"
            ) { editing in
                if !editing {
                    let finalVolume = playback.volume
                    model.updateSettings {
                        $0.volume = finalVolume
                        $0.muted = finalVolume == 0
                    }
                }
            }
            .frame(width: 74)
        }
    }

    private func volumeIconName(playback: PlaybackController) -> String {
        if playback.isMuted || playback.volume == 0 { return "speaker.slash.fill" }
        if playback.volume < 0.45 { return "speaker.wave.1.fill" }
        return "speaker.wave.2.fill"
    }
}
#endif

// MARK: - iPadOS Docked Player Bar

#if os(iOS)
struct IPadPlayerBarView: View {
    @Bindable var model: AppModel
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = BaganTheme.palette(for: colorScheme)
        let playback = model.playback

        if let talk = playback.currentTalk {
            let progress = playback.duration > 0 ? playback.currentTime / playback.duration : 0
            VStack(spacing: 0) {
                BaganProgressTrack(progress: progress, height: 2.5)

                HStack(spacing: 14) {
                    Button {
                        if talk.isVideo { model.isVideoPresented = true } else { model.isNowPlayingPresented = true }
                    } label: {
                        HStack(spacing: 10) {
                            if let teacherId = talk.teacherId {
                                TeacherAvatarView(
                                    teacherId: teacherId,
                                    teacherName: talk.teacherName,
                                    size: 40,
                                    isFeatured: FeaturedTeachers.isFeatured(teacherId)
                                )
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(talk.displayTitle)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(palette.ink)
                                    .lineLimit(1)
                                Text(talk.teacherName)
                                    .font(.caption)
                                    .foregroundStyle(palette.inkMuted)
                                    .lineLimit(1)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    Spacer(minLength: 12)

                    iPadTransportControls(talk: talk, palette: palette)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
            .background(palette.surface)
            .overlay(alignment: .top) {
                Rectangle().fill(palette.rule).frame(height: 1)
            }
        }
    }

    private func iPadTransportControls(talk: Talk, palette: BaganTheme.Palette) -> some View {
        let playback = model.playback
        return HStack(spacing: 8) {
            Button { playback.skip(by: -15) } label: {
                Image(systemName: "gobackward.15")
                    .font(.body)
                    .foregroundStyle(palette.ink)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)

            Button { playback.togglePlayPause() } label: {
                ZStack {
                    Circle()
                        .fill(palette.lacquer)
                        .frame(width: 40, height: 40)
                    if playback.isBuffering {
                        ProgressView().tint(palette.onLacquer)
                    } else {
                        Image(systemName: playback.isPlaying ? "pause.fill" : "play.fill")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(palette.onLacquer)
                    }
                }
                .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)

            Button { playback.skip(by: 15) } label: {
                Image(systemName: "goforward.15")
                    .font(.body)
                    .foregroundStyle(palette.ink)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)

            Button { model.toggleFavorite(talkId: talk.id) } label: {
                Image(systemName: model.isFavorite(talk.id) ? "heart.fill" : "heart")
                    .font(.body)
                    .foregroundStyle(model.isFavorite(talk.id) ? palette.lacquer : palette.inkMuted)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)

            Button { model.isQueuePresented.toggle() } label: {
                Image(systemName: "list.bullet")
                    .font(.body)
                    .foregroundStyle(model.queueTalks.isEmpty ? palette.inkMuted : palette.lacquer)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
        }
    }
}
#endif

// MARK: - iOS Mini Player Accessory

struct MiniPlayerAccessoryView: View {
    @Bindable var model: AppModel
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = BaganTheme.palette(for: colorScheme)
        let playback = model.playback

        if let talk = playback.currentTalk {
            let progress = playback.duration > 0 ? playback.currentTime / playback.duration : 0
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    if let teacherId = talk.teacherId {
                        TeacherAvatarView(
                            teacherId: teacherId,
                            teacherName: talk.teacherName,
                            size: 36,
                            isFeatured: FeaturedTeachers.isFeatured(teacherId)
                        )
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(talk.displayTitle)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(palette.ink)
                            .lineLimit(1)
                        Text(talk.teacherName)
                            .font(.caption2)
                            .foregroundStyle(palette.inkMuted)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)

                    Button {
                        playback.togglePlayPause()
                    } label: {
                        Group {
                            if playback.isBuffering {
                                ProgressView().controlSize(.small)
                            } else {
                                Image(systemName: playback.isPlaying ? "pause.fill" : "play.fill")
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(palette.lacquer)
                            }
                        }
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(playback.isPlaying ? "Pause" : "Play")

                    Button {
                        playback.skip(by: 15)
                    } label: {
                        Image(systemName: "goforward.15")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(palette.ink)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Skip forward 15 seconds")
                }
                .padding(.leading, 14)
                .padding(.trailing, 4)
                .padding(.vertical, 4)

                if playback.duration > 0 {
                    BaganProgressTrack(progress: progress, height: 2)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture {
                if talk.isVideo { model.isVideoPresented = true } else { model.isNowPlayingPresented = true }
            }
        }
    }
}
