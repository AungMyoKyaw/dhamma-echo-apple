import AVKit
import DhammaCore
import PDFKit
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
            .frame(width: 24, height: 24)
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

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = BaganTheme.palette(for: colorScheme)
        let playback = model.playback

        HStack(spacing: 16) {
            trackInfo(palette: palette)
                .frame(minWidth: 220, maxWidth: 290, alignment: .leading)

            Spacer(minLength: 8)

            transportAndScrubber(palette: palette)
                .frame(minWidth: 280, maxWidth: 460)

            Spacer(minLength: 8)

            rightControls(palette: palette)
                .frame(minWidth: 230, alignment: .trailing)
        }
        .padding(.horizontal, 16)
        .frame(height: 82)
        .background(palette.surface)
        .overlay(alignment: .top) {
            Rectangle().fill(palette.rule).frame(height: 1)
        }
        .onChange(of: playback.currentTime) { _, newTime in
            if !isScrubbing {
                scrubPosition = newTime
            }
        }
    }

    @ViewBuilder
    private func trackInfo(palette: BaganTheme.Palette) -> some View {
        if let talk = model.playback.currentTalk {
            HStack(spacing: 10) {
                if let teacherId = talk.teacherId {
                    TeacherAvatarView(
                        teacherId: teacherId,
                        teacherName: talk.teacherName,
                        size: 42,
                        isFeatured: FeaturedTeachers.isFeatured(teacherId)
                    )
                }
                VStack(alignment: .leading, spacing: 2) {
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
                Button {
                    model.toggleFavorite(talkId: talk.id)
                } label: {
                    Image(systemName: model.isFavorite(talk.id) ? "heart.fill" : "heart")
                        .foregroundStyle(model.isFavorite(talk.id) ? palette.lacquer : palette.inkSubtle)
                }
                .buttonStyle(.plain)
            }
        } else {
            Text("Select a talk to listen")
                .font(.subheadline)
                .foregroundStyle(palette.inkSubtle)
        }
    }

    private func transportAndScrubber(palette: BaganTheme.Palette) -> some View {
        let playback = model.playback
        return VStack(spacing: 4) {
            HStack(spacing: 18) {
                Button { playback.skip(by: -15) } label: {
                    Image(systemName: "gobackward.15")
                }
                .buttonStyle(.plain)
                .disabled(playback.currentTalk == nil)

                Button { playback.togglePlayPause() } label: {
                    ZStack {
                        Circle()
                            .fill(palette.lacquer)
                            .frame(width: 34, height: 34)
                        if playback.isBuffering {
                            ProgressView()
                                .controlSize(.small)
                                .tint(palette.onLacquer)
                        } else {
                            Image(systemName: playback.isPlaying ? "pause.fill" : "play.fill")
                                .foregroundStyle(palette.onLacquer)
                        }
                    }
                }
                .buttonStyle(.plain)
                .disabled(playback.currentTalk == nil)

                Button { playback.skip(by: 15) } label: {
                    Image(systemName: "goforward.15")
                }
                .buttonStyle(.plain)
                .disabled(playback.currentTalk == nil)

                Button { Task { await model.advanceToNextInQueue() } } label: {
                    Image(systemName: "forward.end.fill")
                }
                .buttonStyle(.plain)
                .disabled(model.queueTalks.isEmpty)
            }
            .foregroundStyle(palette.ink)

            HStack(spacing: 8) {
                Text(DhammaFormatting.formatDuration(isScrubbing ? scrubPosition : playback.currentTime))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(palette.inkSubtle)
                    .frame(width: 44, alignment: .trailing)

                Slider(
                    value: $scrubPosition,
                    in: 0...max(playback.duration, 1),
                    onEditingChanged: { editing in
                        isScrubbing = editing
                        if !editing {
                            playback.seek(to: scrubPosition)
                        }
                    }
                )
                .tint(palette.lacquer)
                .disabled(playback.duration <= 0)

                Text(DhammaFormatting.formatDuration(playback.duration))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(palette.inkSubtle)
                    .frame(width: 44, alignment: .leading)
            }
        }
    }

    private func rightControls(palette: BaganTheme.Palette) -> some View {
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
                    .foregroundStyle(palette.inkMuted)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            Menu {
                ForEach(SleepTimerOption.presets) { option in
                    Button(option.label) {
                        playback.setSleepTimer(option)
                    }
                }
            } label: {
                Image(systemName: playback.sleepTimerOption == .off ? "moon" : "moon.fill")
                    .foregroundStyle(playback.sleepTimerOption == .off ? palette.inkMuted : palette.lacquer)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Sleep Timer")

            HStack(spacing: 4) {
                Button {
                    model.updateSettings { $0.muted.toggle() }
                } label: {
                    Image(systemName: playback.isMuted || playback.volume == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .foregroundStyle(palette.inkMuted)
                }
                .buttonStyle(.plain)

                Slider(
                    value: Binding(
                        get: { Double(playback.isMuted ? 0 : playback.volume) },
                        set: { val in
                            playback.setVolume(Float(val))
                            model.updateSettings {
                                $0.volume = Float(val)
                                $0.muted = val == 0
                            }
                        }
                    ),
                    in: 0...1
                )
                .frame(width: 72)
                .tint(palette.lacquer)
            }

            AirPlayRoutePickerView()

            if playback.currentTalk?.isVideo == true {
                Button {
                    model.isVideoPresented = true
                } label: {
                    Image(systemName: "play.rectangle")
                        .foregroundStyle(palette.lacquer)
                }
                .buttonStyle(.plain)
                .help("Open Video Player")
            }

            Button {
                model.isQueuePresented.toggle()
            } label: {
                Image(systemName: "list.bullet")
                    .foregroundStyle(model.isQueuePresented ? palette.lacquer : palette.inkMuted)
            }
            .buttonStyle(.plain)
            .help("Up Next Queue")
        }
    }
}
#endif

// MARK: - iOS / iPadOS Mini Player Accessory & Full Now Playing Sheet

struct MiniPlayerAccessoryView: View {
    @Bindable var model: AppModel
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = BaganTheme.palette(for: colorScheme)
        let playback = model.playback

        if let talk = playback.currentTalk {
            HStack(spacing: 10) {
                if let teacherId = talk.teacherId {
                    TeacherAvatarView(
                        teacherId: teacherId,
                        teacherName: talk.teacherName,
                        size: 32,
                        isFeatured: FeaturedTeachers.isFeatured(teacherId)
                    )
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(talk.displayTitle)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(palette.ink)
                        .lineLimit(1)
                    Text(talk.teacherName)
                        .font(.caption2)
                        .foregroundStyle(palette.inkMuted)
                        .lineLimit(1)
                }
                Spacer(minLength: 6)

                Button {
                    playback.togglePlayPause()
                } label: {
                    if playback.isBuffering {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: playback.isPlaying ? "pause.fill" : "play.fill")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(palette.lacquer)
                    }
                }
                .buttonStyle(.plain)

                Button {
                    playback.skip(by: 15)
                } label: {
                    Image(systemName: "goforward.15")
                        .font(.subheadline)
                        .foregroundStyle(palette.ink)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
            .onTapGesture {
                if talk.isVideo {
                    model.isVideoPresented = true
                } else {
                    model.isNowPlayingPresented = true
                }
            }
        }
    }
}

struct NowPlayingSheetView: View {
    @Bindable var model: AppModel
    @State private var isScrubbing = false
    @State private var scrubPosition: Double = 0

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = BaganTheme.palette(for: colorScheme)
        let playback = model.playback

        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    if let talk = playback.currentTalk {
                        if let teacherId = talk.teacherId {
                            TeacherAvatarView(
                                teacherId: teacherId,
                                teacherName: talk.teacherName,
                                size: 128,
                                isFeatured: FeaturedTeachers.isFeatured(teacherId)
                            )
                            .padding(.top, 12)
                        }

                        VStack(spacing: 6) {
                            Text(talk.displayTitle)
                                .font(BaganTheme.headingFont(size: 20))
                                .foregroundStyle(palette.ink)
                                .multilineTextAlignment(.center)
                                .lineSpacing(4)
                            Text(talk.teacherName)
                                .font(.subheadline)
                                .foregroundStyle(palette.inkMuted)
                            FormatBadgeView(talk: talk)
                        }
                        .padding(.horizontal, 16)

                        if let error = playback.errorMessage {
                            HStack {
                                Text(error)
                                    .font(.caption)
                                    .foregroundStyle(palette.danger)
                                Spacer()
                                Button("Retry") { playback.retryCurrentTalk() }
                                    .buttonStyle(.bordered)
                                    .tint(palette.lacquer)
                                    .controlSize(.small)
                            }
                            .padding(12)
                            .background(palette.dangerSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }

                        VStack(spacing: 6) {
                            Slider(
                                value: $scrubPosition,
                                in: 0...max(playback.duration, 1),
                                onEditingChanged: { editing in
                                    isScrubbing = editing
                                    if !editing {
                                        playback.seek(to: scrubPosition)
                                    }
                                }
                            )
                            .tint(palette.lacquer)
                            .disabled(playback.duration <= 0)

                            HStack {
                                Text(DhammaFormatting.formatDuration(isScrubbing ? scrubPosition : playback.currentTime))
                                Spacer()
                                Text(DhammaFormatting.formatDuration(playback.duration))
                            }
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(palette.inkSubtle)
                        }

                        HStack(spacing: 32) {
                            Button { playback.skip(by: -15) } label: {
                                Image(systemName: "gobackward.15")
                                    .font(.title2)
                            }
                            .buttonStyle(.plain)

                            Button { playback.togglePlayPause() } label: {
                                ZStack {
                                    Circle()
                                        .fill(palette.lacquer)
                                        .frame(width: 64, height: 64)
                                    if playback.isBuffering {
                                        ProgressView().tint(palette.onLacquer)
                                    } else {
                                        Image(systemName: playback.isPlaying ? "pause.fill" : "play.fill")
                                            .font(.title)
                                            .foregroundStyle(palette.onLacquer)
                                    }
                                }
                            }
                            .buttonStyle(.plain)

                            Button { playback.skip(by: 15) } label: {
                                Image(systemName: "goforward.15")
                                    .font(.title2)
                            }
                            .buttonStyle(.plain)
                        }
                        .foregroundStyle(palette.ink)

                        HStack(spacing: 14) {
                            Menu {
                                ForEach(PlaybackSettings.validRates, id: \.self) { rate in
                                    Button(DhammaFormatting.formatRate(rate)) {
                                        model.updateSettings { $0.playbackRate = rate }
                                    }
                                }
                            } label: {
                                Label(DhammaFormatting.formatRate(playback.playbackRate), systemImage: "gauge.with.needle")
                                    .font(.caption.weight(.semibold))
                            }
                            .buttonStyle(.bordered)

                            Menu {
                                ForEach(SleepTimerOption.presets) { option in
                                    Button(option.label) { playback.setSleepTimer(option) }
                                }
                            } label: {
                                Label(sleepTimerBadgeText, systemImage: "moon")
                                    .font(.caption.weight(.semibold))
                            }
                            .buttonStyle(.bordered)
                            .tint(playback.sleepTimerOption == .off ? palette.inkMuted : palette.lacquer)

                            Button {
                                model.updateSettings { $0.repeatMode = $0.repeatMode.next }
                            } label: {
                                Image(systemName: playback.repeatMode.systemImage)
                            }
                            .buttonStyle(.bordered)
                            .tint(playback.repeatMode == .off ? palette.inkMuted : palette.lacquer)

                            AirPlayRoutePickerView()
                        }

                        HStack(spacing: 12) {
                            Button {
                                model.toggleFavorite(talkId: talk.id)
                            } label: {
                                Label(
                                    model.isFavorite(talk.id) ? "Favorited" : "Favorite",
                                    systemImage: model.isFavorite(talk.id) ? "heart.fill" : "heart"
                                )
                            }
                            .buttonStyle(.bordered)
                            .tint(model.isFavorite(talk.id) ? palette.lacquer : palette.inkMuted)

                            if talk.isDownloadable {
                                let downloaded = model.userState.downloads[talk.id] != nil
                                Button {
                                    if let rec = model.userState.downloads[talk.id] {
                                        Task { await model.downloadManager.removeDownload(talkId: talk.id, record: rec) }
                                    } else {
                                        model.downloadManager.startDownload(for: talk)
                                    }
                                } label: {
                                    Label(
                                        downloaded ? "Offline" : "Download",
                                        systemImage: downloaded ? "checkmark.circle.fill" : "arrow.down.circle"
                                    )
                                }
                                .buttonStyle(.bordered)
                                .tint(downloaded ? palette.sage : palette.inkMuted)
                            }

                            #if os(iOS)
                            if talk.formatLowercased == "mp3" {
                                Button {
                                    model.sendToWatch(talk: talk)
                                } label: {
                                    Label("Watch", systemImage: "applewatch")
                                }
                                .buttonStyle(.bordered)
                                .tint(palette.inkMuted)
                            }
                            #endif
                        }
                        .font(.caption.weight(.medium))

                        if !model.queueTalks.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                BaganSectionHeading(title: "Up Next", subtitle: "\(model.queueTalks.count) queued")
                                ForEach(model.queueTalks.prefix(10)) { queued in
                                    TalkRowView(talk: queued, model: model)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    } else {
                        BaganEmptyCard(
                            icon: "waveform",
                            title: "Nothing playing",
                            message: "Pick a talk from your library or Explore to begin."
                        )
                    }
                }
                .padding(20)
            }
            .background(palette.paper)
            .navigationTitle("Now Playing")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .onAppear {
            scrubPosition = playback.currentTime
        }
        .onChange(of: playback.currentTime) { _, newVal in
            if !isScrubbing { scrubPosition = newVal }
        }
    }

    private var sleepTimerBadgeText: String {
        if let remaining = model.playback.sleepTimerRemaining {
            return DhammaFormatting.formatDuration(remaining)
        }
        return model.playback.sleepTimerOption.label
    }
}
