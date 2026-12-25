import DhammaCore
import Foundation
import Observation

enum WatchOutputTarget: String, CaseIterable, Identifiable {
    case onWatch = "Watch"
    case onPhone = "iPhone"

    var id: String { rawValue }
}

@MainActor
@Observable
final class WatchAppModel {
    let playback = PlaybackController()
    let connectivity = WatchConnectivityManager()
    var outputTarget: WatchOutputTarget = .onWatch

    init() {
        applySyncedDefaults()
        playback.configureCallbacks(
            onPersistResume: { [weak self] talkId, position, duration, forceSync in
                guard let self else { return }
                let entry = ResumeEntry(
                    talkId: talkId,
                    position: position,
                    duration: duration,
                    updatedAt: Int64(Date().timeIntervalSince1970)
                )
                self.connectivity.sendResumeToPhone(entry, forceSync: forceSync)
            },
            onAdvanceNext: { [weak self] in
                self?.playNextQueued()
            },
            onAdvancePrevious: { [weak self] in
                self?.playback.seek(to: 0)
            }
        )
    }

    func applySyncedDefaults() {
        let snap = connectivity.syncedSnapshot
        playback.setPlaybackRate(snap.playbackRate)
        playback.setRepeatMode(snap.repeatMode)
    }

    func playTrack(_ track: WatchTrackMetadata) {
        if outputTarget == .onPhone {
            connectivity.sendRemoteCommandToPhone(.playTalk, talkId: track.id)
            return
        }
        let localURL = connectivity.localOfflineURL(forTalkId: track.id)
        playback.loadWatchTrack(track, localFileURL: localURL)
    }

    func resumeLatest() {
        if playback.currentTalk != nil {
            playback.togglePlayPause()
            return
        }
        if let firstOffline = connectivity.localWatchTracks.first {
            playTrack(firstOffline)
            return
        }
        if let current = connectivity.syncedSnapshot.currentTalk ?? connectivity.syncedSnapshot.recent.first {
            playTrack(current)
        }
    }

    func playNextQueued() {
        let queue = connectivity.syncedSnapshot.queue
        guard !queue.isEmpty else { return }
        if let currentId = playback.currentTalk?.id,
           let idx = queue.firstIndex(where: { $0.id == currentId }),
           idx + 1 < queue.count {
            playTrack(queue[idx + 1])
        } else if let first = queue.first {
            playTrack(first)
        }
    }

    func triggerPlayPause() {
        if outputTarget == .onPhone {
            connectivity.sendRemoteCommandToPhone(.playPause)
        } else {
            resumeLatest()
        }
    }

    func triggerSkip(by delta: Double) {
        if outputTarget == .onPhone {
            connectivity.sendRemoteCommandToPhone(delta >= 0 ? .skipForward : .skipBackward)
        } else {
            playback.skip(by: delta)
        }
    }
}
