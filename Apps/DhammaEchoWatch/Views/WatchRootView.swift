import DhammaCore
import SwiftUI

struct WatchRootView: View {
    @Bindable var model: WatchAppModel
    @State private var selectedTab = 0

    private let lacquer = Color(red: 0.89, green: 0.54, blue: 0.42)
    private let gold = Color(red: 0.83, green: 0.69, blue: 0.42)
    private let sage = Color(red: 0.53, green: 0.70, blue: 0.58)

    var body: some View {
        Group {
            #if DEBUG
            if WatchScenarioRunner.isWidgetsShowcase {
                WatchWidgetsShowcaseView()
            } else {
                pagerTabs
            }
            #else
            pagerTabs
            #endif
        }
        .tint(lacquer)
        #if DEBUG
        .onAppear {
            if WatchScenarioRunner.currentScenarioID != nil {
                selectedTab = WatchScenarioRunner.applyIfNeeded(to: model)
            }
        }
        #endif
    }

    private var pagerTabs: some View {
        TabView(selection: $selectedTab) {
            nowPlayingTab
                .tag(0)
            onWatchTab
                .tag(1)
            libraryTab
                .tag(2)
        }
        .tabViewStyle(.verticalPage)
    }

    // MARK: - Page 1: Now Playing

    private var nowPlayingTab: some View {
        let activeTitle: String = {
            if model.outputTarget == .onPhone {
                return model.connectivity.syncedSnapshot.currentTalk?.title ?? "iPhone Idle"
            }
            return model.playback.currentTalk?.displayTitle
                ?? model.connectivity.syncedSnapshot.currentTalk?.title
                ?? "Dhamma Echo"
        }()

        let activeTeacher: String = {
            if model.outputTarget == .onPhone {
                return model.connectivity.syncedSnapshot.currentTalk?.teacherName ?? "Tap Library to play"
            }
            return model.playback.currentTalk?.teacherName
                ?? model.connectivity.syncedSnapshot.currentTalk?.teacherName
                ?? "Synced companion"
        }()

        let isPlaying = model.outputTarget == .onPhone
            ? model.connectivity.syncedSnapshot.isPhonePlaying
            : model.playback.isPlaying

        return NavigationStack {
            VStack(spacing: 8) {
                HStack(spacing: 4) {
                    ForEach(WatchOutputTarget.allCases) { target in
                        let selected = model.outputTarget == target
                        Button {
                            model.outputTarget = target
                        } label: {
                            Text(target.rawValue)
                                .font(.caption2.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 4)
                                .background(
                                    selected ? lacquer : Color.white.opacity(0.12),
                                    in: Capsule()
                                )
                                .foregroundStyle(selected ? Color.black : Color.white)
                        }
                        .buttonStyle(.plain)
                    }
                }

                VStack(spacing: 2) {
                    Text(activeTitle)
                        .font(.headline)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                    Text(activeTeacher)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                if model.outputTarget == .onWatch && model.playback.duration > 0 {
                    ProgressView(value: model.playback.currentTime, total: max(model.playback.duration, 1))
                        .tint(lacquer)
                }

                HStack(spacing: 16) {
                    Button {
                        model.triggerSkip(by: -15)
                    } label: {
                        Image(systemName: "gobackward.15")
                            .font(.title3)
                    }
                    .buttonStyle(.plain)

                    Button {
                        model.triggerPlayPause()
                    } label: {
                        ZStack {
                            Circle()
                                .fill(lacquer)
                                .frame(width: 44, height: 44)
                            if model.playback.isBuffering && model.outputTarget == .onWatch {
                                ProgressView().tint(.black)
                            } else {
                                Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                                    .font(.title3)
                                    .foregroundStyle(.black)
                            }
                        }
                    }
                    .buttonStyle(.plain)

                    Button {
                        model.triggerSkip(by: 15)
                    } label: {
                        Image(systemName: "goforward.15")
                            .font(.title3)
                    }
                    .buttonStyle(.plain)
                }

                if model.outputTarget == .onWatch {
                    HStack(spacing: 12) {
                        Button(DhammaFormatting.formatRate(model.playback.playbackRate)) {
                            let rates = PlaybackSettings.validRates
                            let currentIdx = rates.firstIndex(where: { abs($0 - model.playback.playbackRate) < 0.01 }) ?? 1
                            let nextRate = rates[(currentIdx + 1) % rates.count]
                            model.playback.setPlaybackRate(nextRate)
                        }
                        .font(.caption2.monospacedDigit())
                        .buttonStyle(.bordered)

                        Button {
                            let next: SleepTimerOption = model.playback.sleepTimerOption == .off ? .minutes(30) : .off
                            model.playback.setSleepTimer(next)
                        } label: {
                            Label(
                                model.playback.sleepTimerOption == .off ? "Sleep" : "30m",
                                systemImage: model.playback.sleepTimerOption == .off ? "moon" : "moon.fill"
                            )
                            .font(.caption2)
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }
            .padding(.horizontal, 6)
            .navigationTitle("Now Playing")
        }
    }

    // MARK: - Page 2: Offline On Watch

    private var onWatchTab: some View {
        NavigationStack {
            List {
                if model.connectivity.localWatchTracks.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Label("No Offline Audio", systemImage: "applewatch")
                            .font(.headline)
                            .foregroundStyle(sage)
                        Text("Download an MP3 on iPhone and choose Send to Apple Watch to listen without your phone.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 6)
                } else {
                    ForEach(model.connectivity.localWatchTracks) { track in
                        Button {
                            model.outputTarget = .onWatch
                            model.playTrack(track)
                            selectedTab = 0
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(track.title)
                                    .font(.caption.weight(.semibold))
                                    .lineLimit(2)
                                HStack {
                                    Text(track.teacherName)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                    Spacer()
                                    Image(systemName: "arrow.down.circle.fill")
                                        .font(.caption2)
                                        .foregroundStyle(sage)
                                }
                            }
                        }
                        .swipeActions {
                            Button(role: .destructive) {
                                model.connectivity.removeLocalWatchTrack(talkId: track.id)
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                    }
                }
            }
            .navigationTitle("On Watch")
        }
    }

    // MARK: - Page 3: Synced Library (Resume, Favorites, Queue)

    private var libraryTab: some View {
        let snap = model.connectivity.syncedSnapshot
        return NavigationStack {
            List {
                if !snap.queue.isEmpty {
                    Section("Up Next") {
                        ForEach(snap.queue) { track in
                            trackRow(track)
                        }
                    }
                }
                if !snap.recent.isEmpty {
                    Section("Recent") {
                        ForEach(snap.recent) { track in
                            trackRow(track)
                        }
                    }
                }
                if !snap.favorites.isEmpty {
                    Section("Favorites") {
                        ForEach(snap.favorites) { track in
                            trackRow(track)
                        }
                    }
                }
                if snap.queue.isEmpty && snap.recent.isEmpty && snap.favorites.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Label("Waiting for iPhone", systemImage: "iphone.and.arrow.forward")
                            .font(.headline)
                            .foregroundStyle(gold)
                        Text("Open Dhamma Echo on iPhone to sync your favorites, queue, and recent talks.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 6)
                }
            }
            .navigationTitle("Library")
        }
    }

    private func trackRow(_ track: WatchTrackMetadata) -> some View {
        let isOffline = model.connectivity.localOfflineURL(forTalkId: track.id) != nil
        return Button {
            model.playTrack(track)
            selectedTab = 0
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(track.title)
                    .font(.caption.weight(.medium))
                    .lineLimit(2)
                HStack(spacing: 4) {
                    Text(track.teacherName)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer()
                    Image(systemName: isOffline ? "arrow.down.circle.fill" : "wifi")
                        .font(.caption2)
                        .foregroundStyle(isOffline ? sage : gold)
                }
            }
        }
    }
}
