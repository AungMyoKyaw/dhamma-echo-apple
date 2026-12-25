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
    public internal(set) var sleepTimerOption: SleepTimerOption = .off
    public internal(set) var sleepTimerRemaining: TimeInterval?
    public private(set) var sleepTimerFadeOutEnabled = true
    public private(set) var voiceClarityEnabled = false
    public internal(set) var undoSeekTarget: Double?

    /// Exposed for `AVKit.VideoPlayer` on macOS/iOS/iPadOS.
    public let avPlayer: AVPlayer = {
        let player = AVPlayer()
        player.automaticallyWaitsToMinimizeStalling = true
        return player
    }()

    private var candidateURLs: [URL] = []
    private var currentCandidateIndex = 0
    private var pendingStartPosition: Double?
    private var pendingAutoPlay = false
    private var timeObserverToken: Any?
    private var itemStatusObservation: NSKeyValueObservation?
    private var timeControlObservation: NSKeyValueObservation?
    private var endObserver: NSObjectProtocol?
    var interruptionObserver: NSObjectProtocol?
    var routeChangeObserver: NSObjectProtocol?
    var remoteCommandTargets: [(MPRemoteCommand, Any)] = []
    var wasPlayingBeforeInterruption = false
    var sleepTimerTask: Task<Void, Never>?
    var seekHistory: [Double] = []
    var undoSeekClearTask: Task<Void, Never>?
    private var lastPersistedTime: Double = -10
    private var lastPersistedTalkId: Int64?
    var lastWidgetReloadDate: Date = .distantPast
    #if DEBUG
    private var isScenarioPreviewActive = false
    #endif

    private var onPersistResume: (@MainActor (Int64, Double, Double, Bool) async -> Void)?
    var onAdvanceNext: (@MainActor () async -> Void)?
    var onAdvancePrevious: (@MainActor () async -> Void)?
    var onTrackCompleted: (@MainActor (Int64) async -> Void)?

    public init() {
        configurePlayerObservers()
        configureAudioSessionObservers()
        remoteCommandTargets = Self.registerRemoteCommands(for: self)
    }

    isolated deinit {
        sleepTimerTask?.cancel()
        undoSeekClearTask?.cancel()
        if let token = timeObserverToken {
            avPlayer.removeTimeObserver(token)
        }
        itemStatusObservation?.invalidate()
        timeControlObservation?.invalidate()
        for (command, target) in remoteCommandTargets {
            command.removeTarget(target)
        }
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        if let interruptionObserver {
            NotificationCenter.default.removeObserver(interruptionObserver)
        }
        if let routeChangeObserver {
            NotificationCenter.default.removeObserver(routeChangeObserver)
        }
    }

    public func configureCallbacks(
        onPersistResume: @escaping @MainActor (Int64, Double, Double, Bool) async -> Void,
        onAdvanceNext: @escaping @MainActor () async -> Void,
        onAdvancePrevious: @escaping @MainActor () async -> Void,
        onTrackCompleted: (@MainActor (Int64) async -> Void)? = nil
    ) {
        self.onPersistResume = onPersistResume
        self.onAdvanceNext = onAdvanceNext
        self.onAdvancePrevious = onAdvancePrevious
        self.onTrackCompleted = onTrackCompleted
    }

    public func applySettings(_ settings: PlaybackSettings) {
        playbackRate = settings.playbackRate
        volume = settings.volume
        isMuted = settings.muted
        repeatMode = settings.repeatMode
        sleepTimerFadeOutEnabled = settings.sleepTimerFadeOutEnabled
        let clarityChanged = voiceClarityEnabled != settings.voiceClarityEnabled
        voiceClarityEnabled = settings.voiceClarityEnabled
        avPlayer.volume = settings.muted ? 0 : settings.volume
        if clarityChanged {
            applyVoiceClarityMix(to: avPlayer.currentItem)
        }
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
        seekHistory.removeAll()
        undoSeekClearTask?.cancel()
        undoSeekTarget = nil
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
        writeWidgetSnapshot(forceReload: true)
    }

    public func pause() {
        #if DEBUG
        isScenarioPreviewActive = false
        #endif
        avPlayer.pause()
        isPlaying = false
        persistCurrentResume(force: true)
        updateNowPlayingInfo()
        writeWidgetSnapshot(forceReload: true)
    }

    public func stop() {
        #if DEBUG
        isScenarioPreviewActive = false
        #endif
        persistCurrentResume(force: true)
        pendingStartPosition = nil
        pendingAutoPlay = false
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
        deactivateAudioSessionIfNeeded()
    }

    public func seek(to seconds: Double) {
        performSeek(to: seconds, recordUndo: true)
    }

    func performSeek(to seconds: Double, recordUndo: Bool) {
        let clamped = max(0, duration > 0 ? min(seconds, duration) : seconds)
        if recordUndo {
            recordUndoSeekPosition(currentTime, jumpingTo: clamped)
        }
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

    public func setVoiceClarityEnabled(_ enabled: Bool) {
        voiceClarityEnabled = enabled
        applyVoiceClarityMix(to: avPlayer.currentItem)
    }

    public func setSleepTimer(_ option: SleepTimerOption) {
        sleepTimerTask?.cancel()
        sleepTimerTask = nil
        sleepTimerOption = option

        switch option {
        case .off:
            sleepTimerRemaining = nil
            avPlayer.volume = isMuted ? 0 : volume
        case .endOfTrack:
            sleepTimerRemaining = nil
            avPlayer.volume = isMuted ? 0 : volume
        case let .minutes(mins):
            startCountdownSleepTimer(totalSeconds: TimeInterval(mins * 60), labelOption: option)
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
        pendingStartPosition = startPosition > 1.0 ? startPosition : nil
        pendingAutoPlay = autoPlay

        itemStatusObservation = Self.makeItemStatusObservation(item: item, controller: self, autoPlay: autoPlay)

        avPlayer.replaceCurrentItem(with: item)
        avPlayer.volume = isMuted ? 0 : volume
        applyVoiceClarityMix(to: item)

        // Start playback immediately when no deferred seek is needed; otherwise seek once `.readyToPlay`.
        if autoPlay && pendingStartPosition == nil {
            avPlayer.playImmediately(atRate: playbackRate)
            isPlaying = true
        }
        updateNowPlayingInfo()
        writeWidgetSnapshot(forceReload: true)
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

        timeControlObservation = Self.makeTimeControlObservation(player: avPlayer, controller: self)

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

    nonisolated private static func makeItemStatusObservation(
        item: AVPlayerItem,
        controller: PlaybackController,
        autoPlay: Bool
    ) -> NSKeyValueObservation {
        item.observe(\.status, options: [.new]) { [weak controller] observedItem, _ in
            let status = observedItem.status
            let itemDuration = observedItem.duration.seconds
            let errorMessage = observedItem.error?.localizedDescription
            Task { @MainActor [weak controller] in
                controller?.handleItemStatusChange(
                    status: status,
                    itemDuration: itemDuration,
                    errorMessage: errorMessage,
                    autoPlay: autoPlay
                )
            }
        }
    }

    nonisolated private static func makeTimeControlObservation(
        player: AVPlayer,
        controller: PlaybackController
    ) -> NSKeyValueObservation {
        player.observe(\.timeControlStatus, options: [.new]) { [weak controller] observedPlayer, _ in
            let status = observedPlayer.timeControlStatus
            Task { @MainActor [weak controller] in
                controller?.handleTimeControlStatusChange(status)
            }
        }
    }

    private func handleItemStatusChange(
        status: AVPlayerItem.Status,
        itemDuration: Double,
        errorMessage: String?,
        autoPlay: Bool
    ) {
        switch status {
        case .readyToPlay:
            if itemDuration.isFinite && itemDuration > 0 {
                self.duration = itemDuration
            }
            if let deferredStart = self.pendingStartPosition, deferredStart > 1.0 {
                let isLocal = self.candidateURLs.indices.contains(self.currentCandidateIndex)
                    && self.candidateURLs[self.currentCandidateIndex].isFileURL
                let tolerance = isLocal ? CMTime.zero : CMTime(seconds: 0.5, preferredTimescale: 600)
                let shouldPlay = self.pendingAutoPlay
                let clamped = itemDuration.isFinite && itemDuration > 0
                    ? min(deferredStart, max(0, itemDuration - 2))
                    : deferredStart
                self.pendingStartPosition = nil
                self.pendingAutoPlay = false
                let target = CMTime(seconds: clamped, preferredTimescale: 600)
                self.avPlayer.seek(to: target, toleranceBefore: tolerance, toleranceAfter: tolerance) { [weak self] _ in
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        self.currentTime = clamped
                        self.isBuffering = false
                        if shouldPlay {
                            self.avPlayer.playImmediately(atRate: self.playbackRate)
                            self.isPlaying = true
                        }
                        self.updateNowPlayingInfo()
                        self.writeWidgetSnapshot(forceReload: false)
                    }
                }
                return
            }
            self.isBuffering = false
            self.updateNowPlayingInfo()
            self.writeWidgetSnapshot(forceReload: false)
        case .failed:
            if self.currentCandidateIndex + 1 < self.candidateURLs.count {
                self.currentCandidateIndex += 1
                self.loadCurrentCandidate(startPosition: self.currentTime, autoPlay: autoPlay)
            } else {
                self.isPlaying = false
                self.isBuffering = false
                self.errorMessage = errorMessage ?? "Playback failed for this source file."
            }
        case .unknown:
            break
        @unknown default:
            break
        }
    }

    private func handleTimeControlStatusChange(_ status: AVPlayer.TimeControlStatus) {
        #if DEBUG
        guard !self.isScenarioPreviewActive else { return }
        #endif
        switch status {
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

    private func handleTrackDidFinish() async {
        if let talk = currentTalk {
            let talkId = talk.id
            let dur = duration
            currentTime = 0
            lastPersistedTalkId = talkId
            lastPersistedTime = 0
            await onTrackCompleted?(talkId)
            await onPersistResume?(talkId, 0, dur, true)
        }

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
            await self?.onPersistResume?(talkId, pos, dur, force)
        }
    }
}
