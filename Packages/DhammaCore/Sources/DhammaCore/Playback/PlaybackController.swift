import AVFoundation
import Foundation
import MediaPlayer
import Observation
#if canImport(WidgetKit)
import WidgetKit
#endif

/// Unified native `AVPlayer` playback controller across macOS, iOS, iPadOS, and watchOS.
/// Handles background audio sessions, Lock Screen / Control Center Now Playing metadata,
/// remote commands (AirPods / Bluetooth / media keys), offline-first playback with HTTPS
/// fallback retry, queue progression, sleep timer, and periodic resume persistence.
@MainActor
@Observable
public final class PlaybackController {
    public private(set) var currentTalk: Talk?
    public private(set) var isPlaying = false
    public private(set) var isBuffering = false
    public private(set) var currentTime: Double = 0
    public private(set) var duration: Double = 0
    public private(set) var playbackRate: Float = 1.0
    public private(set) var volume: Float = 1.0
    public private(set) var isMuted = false
    public private(set) var repeatMode: RepeatMode = .off
    public private(set) var errorMessage: String?
    public private(set) var sleepTimerOption: SleepTimerOption = .off
    public private(set) var sleepTimerRemaining: TimeInterval?

    /// Exposed for `AVKit.VideoPlayer` on macOS/iOS/iPadOS.
    public let avPlayer: AVPlayer = {
        let player = AVPlayer()
        player.automaticallyWaitsToMinimizeStalling = true
        return player
    }()

    private var candidateURLs: [URL] = []
    private var currentCandidateIndex = 0
    private var timeObserverToken: Any?
    private var itemStatusObservation: NSKeyValueObservation?
    private var timeControlObservation: NSKeyValueObservation?
    private var endObserver: NSObjectProtocol?
    private var sleepTimerTask: Task<Void, Never>?
    private var lastPersistedTime: Double = -10
    private var lastPersistedTalkId: Int64?
    #if DEBUG
    private var isScenarioPreviewActive = false
    #endif

    private var onPersistResume: (@MainActor (Int64, Double, Double) async -> Void)?
    private var onAdvanceNext: (@MainActor () async -> Void)?
    private var onAdvancePrevious: (@MainActor () async -> Void)?

    public init() {
        configurePlayerObservers()
        configureRemoteCommands()
    }

    public func configureCallbacks(
        onPersistResume: @escaping @MainActor (Int64, Double, Double) async -> Void,
        onAdvanceNext: @escaping @MainActor () async -> Void,
        onAdvancePrevious: @escaping @MainActor () async -> Void
    ) {
        self.onPersistResume = onPersistResume
        self.onAdvanceNext = onAdvanceNext
        self.onAdvancePrevious = onAdvancePrevious
    }

    public func applySettings(_ settings: PlaybackSettings) {
        playbackRate = settings.playbackRate
        volume = settings.volume
        isMuted = settings.muted
        repeatMode = settings.repeatMode
        avPlayer.volume = settings.muted ? 0 : settings.volume
        if isPlaying {
            avPlayer.rate = playbackRate
        }
    }

    public func play(talk: Talk, localFileURL: URL?, resumeAt startPosition: Double = 0) {
        if let previous = currentTalk, previous.id != talk.id {
            persistCurrentResume(force: true)
        }

        errorMessage = nil
        #if DEBUG
        isScenarioPreviewActive = false
        #endif
        currentTalk = talk
        currentTime = max(0, startPosition)
        duration = 0

        var candidates: [URL] = []
        if let localFileURL, FileManager.default.fileExists(atPath: localFileURL.path) {
            candidates.append(localFileURL)
        }
        candidates.append(contentsOf: talk.mediaURLCandidates)

        guard !candidates.isEmpty else {
            isPlaying = false
            isBuffering = false
            errorMessage = talk.isPlayableNatively
                ? "No approved HTTPS stream URL available for this talk."
                : "Format \(talk.formatBadge) is not natively playable on Apple devices."
            return
        }

        candidateURLs = candidates
        currentCandidateIndex = 0
        configureAudioSessionIfNeeded()
        loadCurrentCandidate(startPosition: startPosition, autoPlay: true)
    }

    public func loadWatchTrack(_ track: WatchTrackMetadata, localFileURL: URL?) {
        let syntheticTalk = Talk(
            id: track.id,
            title: track.title,
            titleMyanmar: nil,
            format: track.format.isEmpty ? "mp3" : track.format,
            language: "my",
            url: track.streamURLString ?? "",
            fileSize: nil,
            duration: track.durationText,
            dateRecorded: nil,
            location: nil,
            teacherId: nil,
            teacherName: track.teacherName,
            mediaType: "audio"
        )
        play(talk: syntheticTalk, localFileURL: localFileURL, resumeAt: track.resumePosition)
    }

    public func togglePlayPause() {
        if isPlaying {
            pause()
        } else {
            resume()
        }
    }

    public func resume() {
        guard currentTalk != nil else { return }
        #if DEBUG
        isScenarioPreviewActive = false
        #endif
        configureAudioSessionIfNeeded()
        avPlayer.playImmediately(atRate: playbackRate)
        isPlaying = true
        updateNowPlayingInfo()
        writeWidgetSnapshot()
    }

    public func pause() {
        #if DEBUG
        isScenarioPreviewActive = false
        #endif
        avPlayer.pause()
        isPlaying = false
        persistCurrentResume(force: true)
        updateNowPlayingInfo()
        writeWidgetSnapshot()
    }

    public func stop() {
        #if DEBUG
        isScenarioPreviewActive = false
        #endif
        persistCurrentResume(force: true)
        avPlayer.pause()
        avPlayer.replaceCurrentItem(with: nil)
        itemStatusObservation = nil
        currentTalk = nil
        isPlaying = false
        isBuffering = false
        currentTime = 0
        duration = 0
        errorMessage = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    public func seek(to seconds: Double) {
        let clamped = max(0, duration > 0 ? min(seconds, duration) : seconds)
        let target = CMTime(seconds: clamped, preferredTimescale: 600)
        avPlayer.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
        currentTime = clamped
        persistCurrentResume(force: true)
        updateNowPlayingInfo()
    }

    public func skip(by delta: Double) {
        seek(to: currentTime + delta)
    }

    public func setPlaybackRate(_ rate: Float) {
        playbackRate = rate
        if isPlaying {
            avPlayer.rate = rate
        }
        updateNowPlayingInfo()
    }

    public func setVolume(_ newVolume: Float) {
        volume = min(max(newVolume, 0), 1)
        if volume > 0 && isMuted {
            isMuted = false
        }
        avPlayer.volume = isMuted ? 0 : volume
    }

    public func toggleMute() {
        isMuted.toggle()
        avPlayer.volume = isMuted ? 0 : volume
    }

    public func setRepeatMode(_ mode: RepeatMode) {
        repeatMode = mode
    }

    public func retryCurrentTalk() {
        guard let talk = currentTalk else { return }
        let localURL = candidateURLs.first(where: \.isFileURL)
        play(talk: talk, localFileURL: localURL, resumeAt: currentTime)
    }

    public func dismissError() {
        errorMessage = nil
    }

    #if DEBUG
    public func configureScenarioPreview(
        talk: Talk?,
        isPlaying: Bool,
        currentTime: Double = 0,
        duration: Double = 0,
        rate: Float = 1.0,
        repeatMode: RepeatMode = .off,
        sleepOption: SleepTimerOption = .off,
        sleepRemaining: TimeInterval? = nil,
        errorMessage: String? = nil
    ) {
        isScenarioPreviewActive = true
        avPlayer.pause()
        self.currentTalk = talk
        self.isPlaying = isPlaying
        self.isBuffering = false
        self.currentTime = currentTime
        self.duration = duration
        self.playbackRate = rate
        self.repeatMode = repeatMode
        self.sleepTimerOption = sleepOption
        self.sleepTimerRemaining = sleepRemaining
        self.errorMessage = errorMessage
    }
    #endif

    // MARK: - Sleep Timer

    public func setSleepTimer(_ option: SleepTimerOption) {
        sleepTimerTask?.cancel()
        sleepTimerTask = nil
        sleepTimerOption = option

        switch option {
        case .off:
            sleepTimerRemaining = nil
        case .endOfTrack:
            sleepTimerRemaining = nil
        case let .minutes(mins):
            let totalSeconds = TimeInterval(mins * 60)
            sleepTimerRemaining = totalSeconds
            sleepTimerTask = Task { [weak self] in
                let endDate = Date().addingTimeInterval(totalSeconds)
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(1))
                    guard let self else { return }
                    let left = endDate.timeIntervalSinceNow
                    if left <= 0 {
                        self.sleepTimerRemaining = nil
                        self.sleepTimerOption = .off
                        self.pause()
                        return
                    }
                    self.sleepTimerRemaining = left
                }
            }
        }
    }

    // MARK: - Internal AVPlayer Wiring

    private func loadCurrentCandidate(startPosition: Double, autoPlay: Bool) {
        guard currentCandidateIndex < candidateURLs.count else {
            isPlaying = false
            isBuffering = false
            errorMessage = "Unable to load media from approved Dhamma Download hosts."
            return
        }

        let url = candidateURLs[currentCandidateIndex]
        let item = AVPlayerItem(url: url)
        isBuffering = true

        itemStatusObservation = item.observe(\.status, options: [.new]) { [weak self] observedItem, _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                switch observedItem.status {
                case .readyToPlay:
                    let itemDuration = observedItem.duration.seconds
                    if itemDuration.isFinite && itemDuration > 0 {
                        self.duration = itemDuration
                    }
                    self.isBuffering = false
                    self.updateNowPlayingInfo()
                    self.writeWidgetSnapshot()
                case .failed:
                    if self.currentCandidateIndex + 1 < self.candidateURLs.count {
                        self.currentCandidateIndex += 1
                        self.loadCurrentCandidate(startPosition: self.currentTime, autoPlay: autoPlay)
                    } else {
                        self.isPlaying = false
                        self.isBuffering = false
                        self.errorMessage = observedItem.error?.localizedDescription
                            ?? "Playback failed for this source file."
                    }
                case .unknown:
                    break
                @unknown default:
                    break
                }
            }
        }

        avPlayer.replaceCurrentItem(with: item)
        avPlayer.volume = isMuted ? 0 : volume

        if startPosition > 1.0 {
            let seekTime = CMTime(seconds: startPosition, preferredTimescale: 600)
            avPlayer.seek(to: seekTime, toleranceBefore: .zero, toleranceAfter: .zero)
        }

        if autoPlay {
            avPlayer.playImmediately(atRate: playbackRate)
            isPlaying = true
        }
        updateNowPlayingInfo()
        writeWidgetSnapshot()
    }

    private func configurePlayerObservers() {
        let interval = CMTime(seconds: 0.5, preferredTimescale: 600)
        timeObserverToken = avPlayer.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let secs = time.seconds
                if secs.isFinite && secs >= 0 {
                    self.currentTime = secs
                }
                if let itemDur = self.avPlayer.currentItem?.duration.seconds,
                   itemDur.isFinite && itemDur > 0 {
                    self.duration = itemDur
                }
                self.persistCurrentResume(force: false)
            }
        }

        timeControlObservation = avPlayer.observe(\.timeControlStatus, options: [.new]) { [weak self] player, _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                #if DEBUG
                guard !self.isScenarioPreviewActive else { return }
                #endif
                switch player.timeControlStatus {
                case .waitingToPlayAtSpecifiedRate:
                    self.isBuffering = true
                case .playing:
                    self.isBuffering = false
                    self.isPlaying = true
                    self.updateNowPlayingInfo()
                case .paused:
                    self.isBuffering = false
                    self.isPlaying = false
                    self.updateNowPlayingInfo()
                @unknown default:
                    break
                }
            }
        }

        endObserver = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.didPlayToEndTimeNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let finishedObjectID = (notification.object as AnyObject?).map(ObjectIdentifier.init)
            Task { @MainActor [weak self] in
                guard let self,
                      let currentItem = self.avPlayer.currentItem,
                      finishedObjectID == ObjectIdentifier(currentItem) else {
                    return
                }
                await self.handleTrackDidFinish()
            }
        }
    }

    private func handleTrackDidFinish() async {
        persistCurrentResume(force: true)

        if sleepTimerOption == .endOfTrack {
            sleepTimerOption = .off
            sleepTimerRemaining = nil
            pause()
            return
        }

        if repeatMode == .one {
            seek(to: 0)
            resume()
            return
        }

        if let onAdvanceNext {
            await onAdvanceNext()
        } else {
            isPlaying = false
            updateNowPlayingInfo()
        }
    }

    private func persistCurrentResume(force: Bool) {
        guard let talk = currentTalk else { return }
        if !force,
           lastPersistedTalkId == talk.id,
           abs(currentTime - lastPersistedTime) < 5.0 {
            return
        }
        lastPersistedTalkId = talk.id
        lastPersistedTime = currentTime

        let talkId = talk.id
        let pos = currentTime
        let dur = duration
        Task { [weak self] in
            await self?.onPersistResume?(talkId, pos, dur)
        }
    }

    private func configureAudioSessionIfNeeded() {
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

    private func configureRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.isEnabled = true
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.resume() }
            return .success
        }

        center.pauseCommand.isEnabled = true
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.pause() }
            return .success
        }

        center.togglePlayPauseCommand.isEnabled = true
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlayPause() }
            return .success
        }

        center.skipForwardCommand.isEnabled = true
        center.skipForwardCommand.preferredIntervals = [15]
        center.skipForwardCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.skip(by: 15) }
            return .success
        }

        center.skipBackwardCommand.isEnabled = true
        center.skipBackwardCommand.preferredIntervals = [15]
        center.skipBackwardCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.skip(by: -15) }
            return .success
        }

        center.nextTrackCommand.isEnabled = true
        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in await self?.onAdvanceNext?() }
            return .success
        }

        center.previousTrackCommand.isEnabled = true
        center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in await self?.onAdvancePrevious?() }
            return .success
        }

        center.changePlaybackPositionCommand.isEnabled = true
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let positionEvent = event as? MPChangePlaybackPositionCommandEvent else {
                return .commandFailed
            }
            Task { @MainActor in self?.seek(to: positionEvent.positionTime) }
            return .success
        }

        center.changePlaybackRateCommand.isEnabled = true
        center.changePlaybackRateCommand.supportedPlaybackRates = PlaybackSettings.validRates.map { NSNumber(value: $0) }
        center.changePlaybackRateCommand.addTarget { [weak self] event in
            guard let rateEvent = event as? MPChangePlaybackRateCommandEvent else {
                return .commandFailed
            }
            Task { @MainActor in self?.setPlaybackRate(rateEvent.playbackRate) }
            return .success
        }
    }

    private func updateNowPlayingInfo() {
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
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        #if os(macOS)
        MPNowPlayingInfoCenter.default().playbackState = isPlaying ? .playing : .paused
        #endif
    }

    private func writeWidgetSnapshot() {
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
            WidgetCenter.shared.reloadAllTimelines()
            #endif
        }
    }
}
