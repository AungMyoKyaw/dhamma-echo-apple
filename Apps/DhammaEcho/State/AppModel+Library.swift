import DhammaCore
import Foundation

/// Favorites, eBook opening, Apple Watch snapshot/transfer, settings, and history helpers on `AppModel`.
public extension AppModel {
    func toggleFavorite(talkId: Int64) {
        Task {
            let added = (try? await stateStore.toggleFavorite(talkId: talkId)) ?? false
            await refreshUserState()
            if !isUsingFallbackMemoryStore {
                await syncManager.schedulePendingChanges()
            }
            showToast(added ? "Saved to Favorites." : "Removed from Favorites.")
        }
    }

    func isFavorite(_ talkId: Int64) -> Bool {
        userState.favoriteIDs.contains(talkId)
    }

    func openEbook(_ talk: Talk) {
        guard talk.formatLowercased == "pdf" else {
            showToast("Only PDF eBooks can be opened directly in-app.")
            return
        }
        let targetURL: URL?
        if let localURL = downloadManager.localFileURL(forTalkId: talk.id, downloads: userState.downloads) {
            targetURL = localURL
        } else {
            targetURL = talk.mediaURLCandidates.first
        }
        guard let targetURL else {
            showToast("No approved HTTPS PDF URL available.")
            return
        }
        activePDFTalk = talk
        activePDFURL = targetURL
        Task {
            try? await stateStore.recordHistory(talkId: talk.id)
            try? await stateStore.setCurrentTalkId(talk.id)
            await refreshUserState()
            if !isUsingFallbackMemoryStore {
                await syncManager.schedulePendingChanges()
            }
        }
    }

    func sendToWatch(talk: Talk) {
        guard talk.formatLowercased == "mp3" else {
            showToast("Only MP3 audio talks can be sent to Apple Watch.")
            return
        }
        if let localURL = downloadManager.localFileURL(forTalkId: talk.id, downloads: userState.downloads) {
            watchBridge.sendAudioFileToWatch(talk: talk, localFileURL: localURL)
            showToast("Transferring to Apple Watch…")
        } else {
            downloadManager.startDownload(for: talk)
            showToast("Downloading MP3 first — tap Send to Watch once finished.")
        }
    }

    func updateSettings(_ mutate: (inout PlaybackSettings) -> Void) {
        var next = userState.settings
        mutate(&next)
        next.updatedAt = Int64(Date().timeIntervalSince1970)
        next.sanitize()
        playback.applySettings(next)

        Task {
            try? await stateStore.saveSettings(next)
            await refreshUserState()
            if !isUsingFallbackMemoryStore {
                await syncManager.configure(enabled: next.iCloudSyncEnabled)
                await syncManager.schedulePendingChanges()
            }
        }
    }

    func clearHistory() {
        Task {
            try? await stateStore.clearHistory()
            await refreshUserState()
            if !isUsingFallbackMemoryStore {
                await syncManager.schedulePendingChanges()
            }
            showToast("Listening history cleared.")
        }
    }

    func pushWatchSnapshot() {
        let resumes = userState.resumes
        let currentMeta = playback.currentTalk.map {
            WatchTrackMetadata(
                talk: $0,
                resume: ResumeEntry(
                    talkId: $0.id,
                    position: playback.currentTime,
                    duration: playback.duration,
                    updatedAt: Int64(Date().timeIntervalSince1970)
                )
            )
        }
        let recentMeta = recentTalks
            .filter(\.isAudioPlayableNatively)
            .prefix(15)
            .map { WatchTrackMetadata(talk: $0, resume: resumes[$0.id]) }
        let favMeta = favoriteTalks
            .filter(\.isAudioPlayableNatively)
            .prefix(25)
            .map { WatchTrackMetadata(talk: $0, resume: resumes[$0.id]) }
        let queueMeta = queueTalks
            .filter(\.isAudioPlayableNatively)
            .prefix(20)
            .map { WatchTrackMetadata(talk: $0, resume: resumes[$0.id]) }

        let snapshot = WatchLibrarySnapshot(
            generatedAt: Int64(Date().timeIntervalSince1970),
            currentTalk: currentMeta,
            recent: recentMeta,
            favorites: favMeta,
            queue: queueMeta,
            isPhonePlaying: playback.isPlaying,
            playbackRate: playback.playbackRate,
            repeatMode: playback.repeatMode
        )
        watchBridge.pushLibrarySnapshot(snapshot)
    }
}
