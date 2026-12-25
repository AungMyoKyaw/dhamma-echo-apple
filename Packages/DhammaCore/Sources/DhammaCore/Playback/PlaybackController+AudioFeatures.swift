import AVFoundation
import Foundation
#if canImport(MediaToolbox) && !os(watchOS)
import MediaToolbox
#endif

/// Real-time 2nd-order 100 Hz high-pass biquad filter + spoken-word loudness boost with soft clipping.
/// Removes archival cassette rumble and normalizes quiet Dhamma recordings without network calls.
private final class VoiceClarityProcessor: @unchecked Sendable {
    private var sampleRate: Double = 44_100
    private var x1: Float = 0
    private var x2: Float = 0
    private var y1: Float = 0
    private var y2: Float = 0
    private var b0: Float = 1
    private var b1: Float = 0
    private var b2: Float = 0
    private var a1: Float = 0
    private var a2: Float = 0

    func prepare(sampleRate: Double) {
        self.sampleRate = max(8_000, sampleRate)
        let cutoff = 100.0
        let qFactor = 0.7071
        let omega = 2.0 * Double.pi * cutoff / self.sampleRate
        let sinW = sin(omega)
        let cosW = cos(omega)
        let alpha = sinW / (2.0 * qFactor)
        let norm = 1.0 / (1.0 + alpha)

        b0 = Float(((1.0 + cosW) * 0.5) * norm)
        b1 = Float((-(1.0 + cosW)) * norm)
        b2 = b0
        a1 = Float((-2.0 * cosW) * norm)
        a2 = Float((1.0 - alpha) * norm)
        x1 = 0
        x2 = 0
        y1 = 0
        y2 = 0
    }

    func process(bufferList: UnsafeMutablePointer<AudioBufferList>, frameCount: Int) {
        let buffers = UnsafeMutableAudioBufferListPointer(bufferList)
        let gain: Float = 1.35
        for idx in 0..<buffers.count {
            guard let rawData = buffers[idx].mData else { continue }
            let sampleCount = buffers[idx].mDataByteSize > 0
                ? Int(buffers[idx].mDataByteSize) / MemoryLayout<Float>.size
                : frameCount
            let samples = rawData.assumingMemoryBound(to: Float.self)
            var lx1 = x1
            var lx2 = x2
            var ly1 = y1
            var ly2 = y2
            for frame in 0..<sampleCount {
                let input = samples[frame]
                let filtered = b0 * input + b1 * lx1 + b2 * lx2 - a1 * ly1 - a2 * ly2
                lx2 = lx1
                lx1 = input
                ly2 = ly1
                ly1 = filtered
                samples[frame] = tanhf(filtered * gain)
            }
            if idx == 0 {
                x1 = lx1
                x2 = lx2
                y1 = ly1
                y2 = ly2
            }
        }
    }
}

extension PlaybackController {
    func applyVoiceClarityMix(to item: AVPlayerItem?) {
        guard let item else { return }
        guard voiceClarityEnabled else {
            item.audioMix = nil
            return
        }
        guard let asset = item.asset as? AVURLAsset else { return }
        Task { @MainActor [weak self, weak item] in
            guard let self, let item, self.voiceClarityEnabled else { return }
            guard let tracks = try? await asset.loadTracks(withMediaType: .audio),
                  let track = tracks.first else {
                return
            }
            guard let mix = Self.makeVoiceClarityAudioMix(for: track) else { return }
            item.audioMix = mix
        }
    }

    nonisolated private static func makeVoiceClarityAudioMix(for track: AVAssetTrack) -> AVAudioMix? {
        #if canImport(MediaToolbox) && !os(watchOS)
        let processor = VoiceClarityProcessor()
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: Unmanaged.passRetained(processor).toOpaque(),
            init: { tap, clientInfo, tapStorageOut in
                tapStorageOut.pointee = clientInfo
                _ = tap
            },
            finalize: { tap in
                let storage = MTAudioProcessingTapGetStorage(tap)
                Unmanaged<VoiceClarityProcessor>.fromOpaque(storage).release()
            },
            prepare: { tap, _, processingFormat in
                let storage = MTAudioProcessingTapGetStorage(tap)
                let proc = Unmanaged<VoiceClarityProcessor>.fromOpaque(storage).takeUnretainedValue()
                proc.prepare(sampleRate: processingFormat.pointee.mSampleRate)
            },
            unprepare: { _ in },
            process: { tap, numberFrames, _, bufferListInOut, numberFramesOut, flagsOut in
                let status = MTAudioProcessingTapGetSourceAudio(
                    tap,
                    numberFrames,
                    bufferListInOut,
                    flagsOut,
                    nil,
                    numberFramesOut
                )
                guard status == noErr else { return }
                let storage = MTAudioProcessingTapGetStorage(tap)
                let proc = Unmanaged<VoiceClarityProcessor>.fromOpaque(storage).takeUnretainedValue()
                proc.process(bufferList: bufferListInOut, frameCount: Int(numberFramesOut.pointee))
            }
        )

        var tapRef: MTAudioProcessingTap?
        let err = MTAudioProcessingTapCreate(kCFAllocatorDefault, &callbacks, kMTAudioProcessingTapCreationFlag_PostEffects, &tapRef)
        guard err == noErr, let tap = tapRef else {
            return nil
        }

        let params = AVMutableAudioMixInputParameters(track: track)
        params.audioTapProcessor = tap
        let mix = AVMutableAudioMix()
        mix.inputParameters = [params]
        return mix
        #else
        return nil
        #endif
    }

    // MARK: - Undo Seek Ring Buffer

    func recordUndoSeekPosition(_ previousPosition: Double, jumpingTo target: Double) {
        guard abs(target - previousPosition) >= 10 else { return }
        seekHistory.append(previousPosition)
        if seekHistory.count > 5 {
            seekHistory.removeFirst()
        }
        undoSeekTarget = previousPosition
        undoSeekClearTask?.cancel()
        undoSeekClearTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(12))
            guard !Task.isCancelled, let self else { return }
            self.undoSeekTarget = nil
        }
    }

    public func undoLastSeek() {
        guard let target = seekHistory.popLast() ?? undoSeekTarget else { return }
        undoSeekClearTask?.cancel()
        undoSeekTarget = nil
        performSeek(to: target, recordUndo: false)
    }

    public func dismissUndoSeek() {
        undoSeekClearTask?.cancel()
        undoSeekTarget = nil
    }

    // MARK: - Sleep Timer Controls

    public func extendSleepTimer(byMinutes minutes: Int = 15) {
        let extra = TimeInterval(max(1, minutes) * 60)
        if let remaining = sleepTimerRemaining {
            let newTotal = remaining + extra
            startCountdownSleepTimer(totalSeconds: newTotal, labelOption: .minutes(Int((newTotal / 60).rounded())))
        } else {
            setSleepTimer(.minutes(minutes))
        }
    }

    func startCountdownSleepTimer(totalSeconds: TimeInterval, labelOption: SleepTimerOption) {
        sleepTimerTask?.cancel()
        sleepTimerTask = nil
        sleepTimerOption = labelOption
        sleepTimerRemaining = totalSeconds
        let restoreVolume = isMuted ? 0 : volume
        let fadeDuration: TimeInterval = 20.0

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
                    self.avPlayer.volume = self.isMuted ? 0 : self.volume
                    return
                }
                if self.sleepTimerFadeOutEnabled && left <= fadeDuration {
                    let factor = Float(max(0, min(left / fadeDuration, 1)))
                    self.avPlayer.volume = restoreVolume * factor
                }
                self.sleepTimerRemaining = left
            }
        }
    }
}
