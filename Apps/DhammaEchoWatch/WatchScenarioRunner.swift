#if DEBUG
import DhammaCore
import SwiftUI

@MainActor
enum WatchScenarioRunner {
    static var currentScenarioID: String? {
        let args = CommandLine.arguments
        if let idx = args.firstIndex(of: "--scenario"), idx + 1 < args.count {
            return args[idx + 1]
        }
        return ProcessInfo.processInfo.environment["DHAMMA_SCENARIO"]
    }

    static var isWidgetsShowcase: Bool {
        currentScenarioID?.contains("widgets") == true
    }

    static func applyIfNeeded(to model: WatchAppModel) -> Int {
        guard let scenarioID = currentScenarioID else { return 0 }
        let nowSec = Int64(Date().timeIntervalSince1970)

        let track1 = WatchTrackMetadata(
            id: 7283,
            title: "၁။ ကာယမီမံ အလုပ်ပေးတရားတော်",
            teacherName: "မိုးကုတ်ဆရာတော်ဘုရားကြီး",
            format: "mp3",
            durationText: "48:15",
            streamURLString: nil,
            resumePosition: 1122,
            resumeDuration: 2895,
            updatedAt: nowSec
        )
        let track2 = WatchTrackMetadata(
            id: 20099,
            title: "Mindfulness in Daily Life (Singapore)",
            teacherName: "Sayadaw U Jotika",
            format: "mp3",
            durationText: "44:00",
            streamURLString: nil,
            resumePosition: 840,
            resumeDuration: 2640,
            updatedAt: nowSec - 600
        )
        let track3 = WatchTrackMetadata(
            id: 2576,
            title: "မဟာသတိပဋ္ဌာနသုတ္တံ (အပိုင်း ၁)",
            teacherName: "Dr. Nandamalabhivamsa",
            format: "mp3",
            durationText: "57:00",
            streamURLString: nil,
            resumePosition: 0,
            resumeDuration: 3420,
            updatedAt: nowSec - 1800
        )

        let richSnapshot = WatchLibrarySnapshot(
            generatedAt: nowSec,
            currentTalk: track1,
            recent: [track1, track2],
            favorites: [track2, track3],
            queue: [track2, track3],
            isPhonePlaying: true
        )

        return applyRoute(
            scenarioID: scenarioID,
            model: model,
            richSnapshot: richSnapshot,
            offlineTracks: [track1, track2]
        )
    }

    private static func applyRoute(
        scenarioID: String,
        model: WatchAppModel,
        richSnapshot: WatchLibrarySnapshot,
        offlineTracks: [WatchTrackMetadata]
    ) -> Int {
        let activeTalk = Talk(
            id: 7283,
            title: "၁။ ကာယမီမံ အလုပ်ပေးတရားတော်",
            format: "mp3",
            language: "my",
            url: "",
            duration: "48:15",
            teacherId: 16,
            teacherName: "မိုးကုတ်ဆရာတော်ဘုရားကြီး",
            mediaType: "audio"
        )

        if scenarioID.contains("iphone-remote") {
            model.outputTarget = .onPhone
            model.connectivity.configureScenarioPreview(
                syncedSnapshot: richSnapshot,
                localWatchTracks: offlineTracks,
                transferredTalkIDs: [7283, 20099]
            )
            return 0
        }
        if scenarioID.contains("offline-tracks-empty") {
            model.connectivity.configureScenarioPreview(syncedSnapshot: richSnapshot, localWatchTracks: [])
            return 1
        }
        if scenarioID.contains("offline-tracks") {
            model.connectivity.configureScenarioPreview(
                syncedSnapshot: richSnapshot,
                localWatchTracks: offlineTracks,
                transferredTalkIDs: [7283, 20099]
            )
            return 1
        }
        if scenarioID.contains("synced-library-waiting") {
            model.connectivity.configureScenarioPreview(syncedSnapshot: .empty, localWatchTracks: [])
            return 2
        }
        let watchDir = AppStoragePaths.sharedContainerDirectory().appendingPathComponent("WatchAudio", isDirectory: true)
        try? FileManager.default.createDirectory(at: watchDir, withIntermediateDirectories: true)
        try? Data("MP3".utf8).write(to: watchDir.appendingPathComponent("talk-7283.mp3"))

        if scenarioID.contains("synced-library") {
            model.connectivity.configureScenarioPreview(
                syncedSnapshot: richSnapshot,
                localWatchTracks: [offlineTracks[0]],
                transferredTalkIDs: [7283]
            )
            return 2
        }

        model.outputTarget = .onWatch
        model.connectivity.configureScenarioPreview(
            syncedSnapshot: richSnapshot,
            localWatchTracks: offlineTracks,
            transferredTalkIDs: [7283, 20099]
        )
        model.playback.configureScenarioPreview(
            talk: activeTalk,
            isPlaying: true,
            currentTime: 1122,
            duration: 2895,
            rate: 1.25,
            sleepOption: .minutes(30),
            sleepRemaining: 1800
        )
        return 0
    }
}

struct WatchWidgetsShowcaseView: View {
    private let lacquer = Color(red: 0.89, green: 0.54, blue: 0.42)

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 4) {
                            Image(systemName: "headphones")
                                .foregroundStyle(lacquer)
                            Text("Dhamma Echo")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(lacquer)
                        }
                        Text("ကာယမီမံ အလုပ်ပေးတရားတော်")
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                        Text("မိုးကုတ်ဆရာတော်ဘုရားကြီး")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        ProgressView(value: 0.42)
                            .tint(lacquer)
                    }
                    .padding(10)
                    .background(Color.white.opacity(0.11), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                    HStack(spacing: 10) {
                        ZStack {
                            Circle()
                                .fill(Color.white.opacity(0.14))
                                .frame(width: 44, height: 44)
                            Image(systemName: "waveform")
                                .font(.title3)
                                .foregroundStyle(lacquer)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Label("Metta Discourse", systemImage: "headphones")
                                .font(.caption2.weight(.medium))
                                .lineLimit(1)
                            Text("Circular & Inline")
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(.horizontal, 6)
            }
            .navigationTitle("Smart Stack")
        }
    }
}
#endif
