import AVFoundation
import Foundation
import MediaPlayer
#if canImport(WidgetKit)
import WidgetKit
#endif

extension PlaybackController {
    func configureAudioSessionObservers() {
        #if os(iOS) || os(watchOS)
        let center = NotificationCenter.default
        interruptionObserver = center.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let typeRaw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let optionsRaw = notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            Task { @MainActor [weak self] in
                guard let self, let typeRaw, let type = AVAudioSession.InterruptionType(rawValue: typeRaw) else {
                    return
                }
                switch type {
                case .began:
                    self.wasPlayingBeforeInterruption = self.isPlaying
                    if self.isPlaying {
                        self.pause()
                    }
                case .ended:
                    let options = AVAudioSession.InterruptionOptions(rawValue: optionsRaw)
                    if self.wasPlayingBeforeInterruption && options.contains(.shouldResume) {
                        self.resume()
                    }
                    self.wasPlayingBeforeInterruption = false
                @unknown default:
                    break
                }
            }
        }

        routeChangeObserver = center.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let reasonRaw = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            Task { @MainActor [weak self] in
                guard let self,
                      let reasonRaw,
                      AVAudioSession.RouteChangeReason(rawValue: reasonRaw) == .oldDeviceUnavailable,
                      self.isPlaying else {
                    return
                }
                self.pause()
            }
        }
        #endif
    }

    func configureAudioSessionIfNeeded() {
        #if os(iOS) || os(watchOS)
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .spokenAudio, policy: .longFormAudio)
            try session.setActive(true)
        } catch {
            // Do not crash playback if simulator audio session reports transient activation error.
        }
        #endif
    }

    func deactivateAudioSessionIfNeeded() {
        #if os(iOS) || os(watchOS)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif
    }

    nonisolated static func registerRemoteCommands(for controller: PlaybackController) -> [(MPRemoteCommand, Any)] {
        let center = MPRemoteCommandCenter.shared()
        var tokens: [(MPRemoteCommand, Any)] = []

        center.playCommand.isEnabled = true
        tokens.append((center.playCommand, center.playCommand.addTarget { [weak controller] _ in
            Task { @MainActor [weak controller] in controller?.resume() }
            return .success
        }))

        center.pauseCommand.isEnabled = true
        tokens.append((center.pauseCommand, center.pauseCommand.addTarget { [weak controller] _ in
            Task { @MainActor [weak controller] in controller?.pause() }
            return .success
        }))

        center.togglePlayPauseCommand.isEnabled = true
        tokens.append((center.togglePlayPauseCommand, center.togglePlayPauseCommand.addTarget { [weak controller] _ in
            Task { @MainActor [weak controller] in controller?.togglePlayPause() }
            return .success
        }))

        center.skipForwardCommand.isEnabled = true
        center.skipForwardCommand.preferredIntervals = [15]
        tokens.append((center.skipForwardCommand, center.skipForwardCommand.addTarget { [weak controller] _ in
            Task { @MainActor [weak controller] in controller?.skip(by: 15) }
            return .success
        }))

        center.skipBackwardCommand.isEnabled = true
        center.skipBackwardCommand.preferredIntervals = [15]
        tokens.append((center.skipBackwardCommand, center.skipBackwardCommand.addTarget { [weak controller] _ in
            Task { @MainActor [weak controller] in controller?.skip(by: -15) }
            return .success
        }))

        center.nextTrackCommand.isEnabled = true
        tokens.append((center.nextTrackCommand, center.nextTrackCommand.addTarget { [weak controller] _ in
            Task { @MainActor [weak controller] in await controller?.onAdvanceNext?() }
            return .success
        }))

        center.previousTrackCommand.isEnabled = true
        tokens.append((center.previousTrackCommand, center.previousTrackCommand.addTarget { [weak controller] _ in
            Task { @MainActor [weak controller] in await controller?.onAdvancePrevious?() }
            return .success
        }))

        center.changePlaybackPositionCommand.isEnabled = true
        tokens.append((center.changePlaybackPositionCommand, center.changePlaybackPositionCommand.addTarget { [weak controller] event in
            guard let positionEvent = event as? MPChangePlaybackPositionCommandEvent else {
                return .commandFailed
            }
            let positionTime = positionEvent.positionTime
            Task { @MainActor [weak controller] in controller?.seek(to: positionTime) }
            return .success
        }))

        center.changePlaybackRateCommand.isEnabled = true
        center.changePlaybackRateCommand.supportedPlaybackRates = PlaybackSettings.validRates.map { NSNumber(value: $0) }
        tokens.append((center.changePlaybackRateCommand, center.changePlaybackRateCommand.addTarget { [weak controller] event in
            guard let rateEvent = event as? MPChangePlaybackRateCommandEvent else {
                return .commandFailed
            }
            let rate = rateEvent.playbackRate
            Task { @MainActor [weak controller] in controller?.setPlaybackRate(rate) }
            return .success
        }))

        return tokens
    }

    func updateNowPlayingInfo() {
        guard let talk = currentTalk else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: talk.displayTitle,
            MPMediaItemPropertyArtist: talk.teacherName,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? Double(playbackRate) : 0.0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: Double(playbackRate),
        ]
        if duration > 0 {
            info[MPMediaItemPropertyPlaybackDuration] = duration
        }
        if let artwork = NowPlayingArtworkProvider.artwork(for: talk.teacherId) {
            info[MPMediaItemPropertyArtwork] = artwork
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        #if os(macOS)
        MPNowPlayingInfoCenter.default().playbackState = isPlaying ? .playing : .paused
        #endif
    }

    func writeWidgetSnapshot(forceReload: Bool = false) {
        guard let talk = currentTalk else { return }
        let snapshot = WidgetResumeSnapshot(
            talkId: talk.id,
            title: talk.displayTitle,
            teacherName: talk.teacherName,
            position: currentTime,
            duration: duration,
            isPlaying: isPlaying,
            updatedAt: Date()
        )
        if let data = try? JSONEncoder().encode(snapshot) {
            try? data.write(to: AppStoragePaths.widgetSnapshotURL(), options: .atomic)
            #if canImport(WidgetKit)
            let now = Date()
            if forceReload || now.timeIntervalSince(lastWidgetReloadDate) >= 60 {
                lastWidgetReloadDate = now
                WidgetCenter.shared.reloadAllTimelines()
            }
            #endif
        }
    }
}
