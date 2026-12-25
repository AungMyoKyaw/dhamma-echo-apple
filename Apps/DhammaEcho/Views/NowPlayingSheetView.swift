import DhammaCore
import SwiftUI

struct NowPlayingSheetView: View {
    @Bindable var model: AppModel
    @State private var isScrubbing = false
    @State private var scrubPosition: Double = 0
    @State private var showStudySheet = false

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = BaganTheme.palette(for: colorScheme)
        let playback = model.playback

        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    if let talk = playback.currentTalk {
                        nowPlayingArtwork(talk: talk, palette: palette)
                        nowPlayingTitleBlock(talk: talk, palette: palette)

                        if let error = playback.errorMessage {
                            errorBanner(error: error, palette: palette)
                        }

                        scrubberSection(palette: palette)
                        transportSection(palette: palette)
                        secondaryControlsBar(palette: palette)
                        talkActionBar(talk: talk, palette: palette)

                        StudyBookmarksSection(
                            talkId: talk.id,
                            currentPosition: playback.currentTime,
                            currentPageIndex: nil,
                            model: model
                        ) { bookmark in
                            playback.seek(to: bookmark.position)
                        }

                        if !model.queueTalks.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                BaganSectionHeading(
                                    title: "Up Next",
                                    subtitle: "\(model.queueTalks.count) queued"
                                )
                                ForEach(model.queueTalks.prefix(10)) { queued in
                                    TalkRowView(talk: queued, model: model)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 4)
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
                .frame(maxWidth: 580)
                .frame(maxWidth: .infinity)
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
        #if os(iOS)
        .presentationDragIndicator(.visible)
        #elseif os(macOS)
        .frame(minWidth: 480, minHeight: 580)
        #endif
        .sheet(isPresented: $showStudySheet) {
            NavigationStack {
                ScrollView {
                    TranscriptGlossaryView(talk: model.playback.currentTalk, model: model)
                        .padding(18)
                }
                .background(palette.paper)
                .navigationTitle("Study Aids")
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { showStudySheet = false }
                    }
                }
            }
            #if os(macOS)
            .frame(minWidth: 460, minHeight: 460)
            #endif
        }
        .onAppear {
            scrubPosition = playback.currentTime
        }
        .onChange(of: playback.currentTime) { _, newVal in
            if !isScrubbing { scrubPosition = newVal }
        }
    }

    private func nowPlayingArtwork(talk: Talk, palette: BaganTheme.Palette) -> some View {
        ZStack {
            Circle()
                .fill(palette.goldSoft.opacity(0.65))
                .frame(width: 172, height: 172)
            if let teacherId = talk.teacherId {
                TeacherAvatarView(
                    teacherId: teacherId,
                    teacherName: talk.teacherName,
                    size: 152,
                    isFeatured: FeaturedTeachers.isFeatured(teacherId)
                )
            } else {
                Image(systemName: "waveform")
                    .font(.largeTitle)
                    .foregroundStyle(palette.gold)
            }
        }
        .padding(.top, 8)
    }

    private func nowPlayingTitleBlock(talk: Talk, palette: BaganTheme.Palette) -> some View {
        VStack(spacing: 8) {
            Text(talk.displayTitle)
                .font(BaganTheme.headingFont(size: 21))
                .foregroundStyle(palette.ink)
                .multilineTextAlignment(.center)
                .lineSpacing(5)
            Text(talk.teacherName)
                .font(.subheadline)
                .foregroundStyle(palette.inkMuted)
                .multilineTextAlignment(.center)
            HStack(spacing: 8) {
                FormatBadgeView(talk: talk)
                if model.userState.downloads[talk.id] != nil {
                    Label("Offline", systemImage: "arrow.down.circle.fill")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(palette.sage)
                }
            }
        }
        .padding(.horizontal, 12)
    }

    private func errorBanner(error: String, palette: BaganTheme.Palette) -> some View {
        HStack {
            Text(error)
                .font(.caption)
                .foregroundStyle(palette.danger)
            Spacer()
            Button("Retry") { model.playback.retryCurrentTalk() }
                .buttonStyle(BaganSecondaryButtonStyle(compact: true))
        }
        .padding(12)
        .background(palette.dangerSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func scrubberSection(palette: BaganTheme.Palette) -> some View {
        let playback = model.playback
        let elapsed = isScrubbing ? scrubPosition : playback.currentTime
        let remaining = max(0, playback.duration - elapsed)

        return VStack(spacing: 4) {
            BaganScrubber(
                value: $scrubPosition,
                range: 0...max(playback.duration, 1),
                isDisabled: playback.duration <= 0,
                trackHeight: 5,
                thumbSize: 14,
                alwaysShowThumb: true,
                accessibilityLabelText: "Playback position",
                accessibilityStep: 15,
                valueFormatter: { pos in
                    if playback.duration > 0 {
                        return "\(DhammaFormatting.formatDuration(pos)) of \(DhammaFormatting.formatDuration(playback.duration))"
                    }
                    return DhammaFormatting.formatDuration(pos)
                },
                onEditingChanged: { editing in
                    isScrubbing = editing
                    if !editing {
                        playback.seek(to: scrubPosition)
                    }
                }
            )

            HStack {
                Text(DhammaFormatting.formatDuration(elapsed))
                Spacer()
                if let undoTarget = playback.undoSeekTarget {
                    Button {
                        playback.undoLastSeek()
                    } label: {
                        Label("Undo seek (\(DhammaFormatting.formatDuration(undoTarget)))", systemImage: "arrow.uturn.backward")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(palette.lacquer)
                    }
                    .buttonStyle(.plain)
                    Spacer()
                }
                Text(playback.duration > 0 ? "-\(DhammaFormatting.formatDuration(remaining))" : "--:--")
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(palette.inkSubtle)
        }
    }

    private func transportSection(palette: BaganTheme.Palette) -> some View {
        let playback = model.playback
        return HStack(spacing: 28) {
            Button {
                model.updateSettings { $0.repeatMode = $0.repeatMode.next }
            } label: {
                Image(systemName: playback.repeatMode.systemImage)
                    .font(.title3)
                    .foregroundStyle(playback.repeatMode == .off ? palette.inkSubtle : palette.lacquer)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(playback.repeatMode.label)

            Button { playback.skip(by: -15) } label: {
                Image(systemName: "gobackward.15")
                    .font(.title2)
                    .frame(width: 48, height: 48)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Skip backward 15 seconds")

            Button { playback.togglePlayPause() } label: {
                ZStack {
                    Circle()
                        .fill(palette.lacquer)
                        .frame(width: 68, height: 68)
                    if playback.isBuffering {
                        ProgressView().tint(palette.onLacquer)
                    } else {
                        Image(systemName: playback.isPlaying ? "pause.fill" : "play.fill")
                            .font(.title)
                            .foregroundStyle(palette.onLacquer)
                            .offset(x: playback.isPlaying ? 0 : 2)
                    }
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(playback.isPlaying ? "Pause" : "Play")

            Button { playback.skip(by: 15) } label: {
                Image(systemName: "goforward.15")
                    .font(.title2)
                    .frame(width: 48, height: 48)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Skip forward 15 seconds")

            Button { Task { await model.advanceToNextInQueue() } } label: {
                Image(systemName: "forward.end.fill")
                    .font(.title3)
                    .foregroundStyle(model.queueTalks.isEmpty ? palette.inkSubtle.opacity(0.45) : palette.ink)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .disabled(model.queueTalks.isEmpty)
            .accessibilityLabel("Next track")
        }
        .foregroundStyle(palette.ink)
    }

    private func secondaryControlsBar(palette: BaganTheme.Palette) -> some View {
        let playback = model.playback
        return HStack(spacing: 12) {
            Menu {
                ForEach(PlaybackSettings.validRates, id: \.self) { rate in
                    Button(DhammaFormatting.formatRate(rate)) {
                        model.updateSettings { $0.playbackRate = rate }
                    }
                }
            } label: {
                Label(DhammaFormatting.formatRate(playback.playbackRate), systemImage: "gauge.with.needle")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(palette.surfaceSoft, in: Capsule())
                    .foregroundStyle(palette.ink)
            }

            Menu {
                ForEach(SleepTimerOption.presets) { option in
                    Button(option.label(for: model.currentLocale)) { playback.setSleepTimer(option) }
                }
                if playback.sleepTimerRemaining != nil {
                    Divider()
                    Button("+15 min") { playback.extendSleepTimer(byMinutes: 15) }
                }
            } label: {
                Label(sleepTimerBadgeText, systemImage: playback.sleepTimerOption == .off ? "moon" : "moon.fill")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(
                        playback.sleepTimerOption == .off ? palette.surfaceSoft : palette.lacquerSoft,
                        in: Capsule()
                    )
                    .foregroundStyle(playback.sleepTimerOption == .off ? palette.ink : palette.lacquer)
            }

            AirPlayRoutePickerView()
                .frame(minWidth: 44, minHeight: 44)
                .background(palette.surfaceSoft, in: Circle())
        }
    }

    private func talkActionBar(talk: Talk, palette: BaganTheme.Palette) -> some View {
        let isFav = model.isFavorite(talk.id)
        let downloadProgress = model.downloadManager.activeProgress[talk.id]

        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                Button {
                    model.toggleFavorite(talkId: talk.id)
                } label: {
                    Label(
                        isFav ? "Favorited" : "Favorite",
                        systemImage: isFav ? "heart.fill" : "heart"
                    )
                }
                .buttonStyle(BaganSecondaryButtonStyle(compact: true))
                .foregroundStyle(isFav ? palette.lacquer : palette.ink)

                Button {
                    showStudySheet = true
                } label: {
                    Label("Study", systemImage: "text.book.closed")
                }
                .buttonStyle(BaganSecondaryButtonStyle(compact: true))

                Button {
                    model.isMeditationPresented = true
                } label: {
                    Label("Sit", systemImage: "bell")
                }
                .buttonStyle(BaganSecondaryButtonStyle(compact: true))

                if let shareURL = model.downloadManager.localFileURL(forTalkId: talk.id, downloads: model.userState.downloads)
                    ?? talk.validatedHTTPSURL {
                    ShareLink(item: shareURL, subject: Text(talk.displayTitle), message: Text(talk.teacherName)) {
                        Label("Share", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(BaganSecondaryButtonStyle(compact: true))
                }

                if talk.isDownloadable {
                    let downloaded = model.downloadManager.localFileURL(forTalkId: talk.id, downloads: model.userState.downloads) != nil
                    if let progress = downloadProgress {
                        HStack(spacing: 6) {
                            ProgressView(value: progress)
                                .progressViewStyle(.circular)
                                .controlSize(.small)
                                .tint(palette.sage)
                            Text("\(Int(progress * 100))%")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(palette.sage)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(palette.sageSoft, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    } else {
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
                        .buttonStyle(BaganSecondaryButtonStyle(compact: true))
                        .foregroundStyle(downloaded ? palette.sage : palette.ink)
                    }
                }

                #if os(iOS)
                if talk.formatLowercased == "mp3" {
                    Button {
                        model.sendToWatch(talk: talk)
                    } label: {
                        Label("Watch", systemImage: "applewatch")
                    }
                    .buttonStyle(BaganSecondaryButtonStyle(compact: true))
                }
                #endif
            }
        }
    }

    private var sleepTimerBadgeText: String {
        if let remaining = model.playback.sleepTimerRemaining {
            return DhammaFormatting.formatDuration(remaining)
        }
        return model.playback.sleepTimerOption.label(for: model.currentLocale)
    }
}
