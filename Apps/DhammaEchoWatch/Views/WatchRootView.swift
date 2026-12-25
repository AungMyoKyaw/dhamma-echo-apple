import DhammaCore
import SwiftUI
#if os(watchOS)
import WatchKit
#endif

#if os(watchOS)
private struct WatchVolumeControlView: WKInterfaceObjectRepresentable {
    func makeWKInterfaceObject(context: Context) -> WKInterfaceVolumeControl {
        WKInterfaceVolumeControl(origin: .local)
    }

    func updateWKInterfaceObject(_ wkInterfaceObject: WKInterfaceVolumeControl, context: Context) {}
}
#endif

struct WatchRootView: View {
    @Bindable var model: WatchAppModel
    @State private var selectedTab = 0
    @State private var showSleepSheet = false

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
        .sheet(isPresented: $showSleepSheet) {
            sleepTimerSheet
        }
        .onChange(of: model.connectivity.syncedSnapshot.generatedAt) { _, _ in
            model.applySyncedDefaults()
        }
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
            nowPlayingTab.tag(0)
            onWatchTab.tag(1)
            libraryTab.tag(2)
        }
        .tabViewStyle(.verticalPage)
    }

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
            ScrollView {
                VStack(spacing: 8) {
                    outputTargetPicker

                    VStack(spacing: 2) {
                        Text(activeTitle)
                            .font(.headline)
                            .lineLimit(2)
                            .multilineTextAlignment(.center)
                            .padding(.vertical, 1)
                        Text(activeTeacher)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .padding(.vertical, 1)
                    }

                    if model.outputTarget == .onWatch && model.playback.duration > 0 {
                        ProgressView(value: model.playback.currentTime, total: max(model.playback.duration, 1))
                            .tint(lacquer)
                    }

                    transportRow(isPlaying: isPlaying)

                    if model.outputTarget == .onWatch {
                        watchControlsRow
                        #if os(watchOS)
                        WatchVolumeControlView()
                            .frame(height: 28)
                        #endif
                    }
                }
                .padding(.horizontal, 6)
                .padding(.bottom, 10)
            }
            .navigationTitle("Now Playing")
        }
    }

    private var outputTargetPicker: some View {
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
    }

    private func transportRow(isPlaying: Bool) -> some View {
        HStack(spacing: 14) {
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
    }

    private var watchControlsRow: some View {
        HStack(spacing: 8) {
            Button(DhammaFormatting.formatRate(model.playback.playbackRate)) {
                let rates = PlaybackSettings.validRates
                let currentIdx = rates.firstIndex(where: { abs($0 - model.playback.playbackRate) < 0.01 }) ?? 1
                let nextRate = rates[(currentIdx + 1) % rates.count]
                model.playback.setPlaybackRate(nextRate)
            }
            .font(.caption2.monospacedDigit())
            .buttonStyle(.bordered)

            Button {
                showSleepSheet = true
            } label: {
                Label(sleepLabel, systemImage: model.playback.sleepTimerOption == .off ? "moon" : "moon.fill")
                    .font(.caption2.monospacedDigit())
            }
            .buttonStyle(.bordered)
        }
    }

    private var sleepLabel: String {
        if let remaining = model.playback.sleepTimerRemaining {
            return DhammaFormatting.formatDuration(remaining)
        }
        return model.playback.sleepTimerOption == .off ? "Sleep" : model.playback.sleepTimerOption.label
    }

    private var sleepTimerSheet: some View {
        NavigationStack {
            List {
                ForEach(SleepTimerOption.presets) { option in
                    Button {
                        model.playback.setSleepTimer(option)
                        showSleepSheet = false
                    } label: {
                        HStack {
                            Text(option.label)
                            Spacer()
                            if model.playback.sleepTimerOption == option {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(lacquer)
                            }
                        }
                    }
                }
                if model.playback.sleepTimerRemaining != nil {
                    Button("+15 min") {
                        model.playback.extendSleepTimer(byMinutes: 15)
                        showSleepSheet = false
                    }
                }
            }
            .navigationTitle("Sleep Timer")
        }
    }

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

    private var libraryTab: some View {
        let snap = model.connectivity.syncedSnapshot
        return NavigationStack {
            List {
                if !snap.queue.isEmpty {
                    Section("Up Next") {
                        ForEach(snap.queue) { track in trackRow(track) }
                    }
                }
                if !snap.recent.isEmpty {
                    Section("Recent") {
                        ForEach(snap.recent) { track in trackRow(track) }
                    }
                }
                if !snap.favorites.isEmpty {
                    Section("Favorites") {
                        ForEach(snap.favorites) { track in trackRow(track) }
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
