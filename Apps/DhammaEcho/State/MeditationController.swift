import AVFoundation
import DhammaCore
import Foundation
import Observation

/// Zero-network silent meditation timer with synthesized Burmese kyizi/temple bell harmonics.
@MainActor
@Observable
public final class MeditationController {
    public var durationMinutes: Int = 20
    public var intervalMinutes: Int = 0
    public var sitAfterTalkEnabled = false

    public private(set) var isRunning = false
    public private(set) var remainingSeconds: TimeInterval = 0
    public private(set) var totalSeconds: TimeInterval = 0

    private var timerTask: Task<Void, Never>?
    private var bellPlayer: AVAudioPlayer?
    private var lastIntervalBellElapsed = 0
    private var linkedTalkId: Int64?
    private var onSessionComplete: (@MainActor (MeditationSession) async -> Void)?

    public init() {}

    public func setCompletionHandler(_ handler: @escaping @MainActor (MeditationSession) async -> Void) {
        self.onSessionComplete = handler
    }

    public func start(talkId: Int64? = nil) {
        stop(savePartial: false)
        linkedTalkId = talkId
        let total = TimeInterval(max(1, durationMinutes) * 60)
        totalSeconds = total
        remainingSeconds = total
        lastIntervalBellElapsed = 0
        isRunning = true
        playKyiziBell()

        let intervalSec = intervalMinutes * 60
        timerTask = Task { [weak self] in
            let endDate = Date().addingTimeInterval(total)
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self else { return }
                let left = endDate.timeIntervalSinceNow
                if left <= 0 {
                    self.remainingSeconds = 0
                    self.isRunning = false
                    self.playKyiziBell()
                    let session = MeditationSession(
                        durationSeconds: Int(self.totalSeconds),
                        bellIntervalSeconds: intervalSec,
                        talkId: self.linkedTalkId
                    )
                    await self.onSessionComplete?(session)
                    return
                }
                self.remainingSeconds = left
                if intervalSec > 0 {
                    let elapsed = Int(self.totalSeconds - left)
                    if elapsed >= self.lastIntervalBellElapsed + intervalSec && left > 5 {
                        self.lastIntervalBellElapsed = (elapsed / intervalSec) * intervalSec
                        self.playKyiziBell(soft: true)
                    }
                }
            }
        }
    }

    public func stop(savePartial: Bool = false) {
        timerTask?.cancel()
        timerTask = nil
        if savePartial && isRunning {
            let elapsed = Int(totalSeconds - remainingSeconds)
            if elapsed >= 60 {
                let session = MeditationSession(
                    durationSeconds: elapsed,
                    bellIntervalSeconds: intervalMinutes * 60,
                    talkId: linkedTalkId
                )
                Task { await onSessionComplete?(session) }
            }
        }
        isRunning = false
        remainingSeconds = 0
        totalSeconds = 0
    }

    public func playKyiziBell(soft: Bool = false) {
        let wavData = Self.synthesizeKyiziBellWAV(amplitude: soft ? 0.25 : 0.45)
        bellPlayer = try? AVAudioPlayer(data: wavData)
        bellPlayer?.prepareToPlay()
        bellPlayer?.play()
    }

    private struct BellPartial {
        let freq: Double
        let amp: Double
        let decay: Double
    }

    /// Synthesizes a warm 3.5s harmonic temple bell PCM WAV in memory (zero bundled audio bloat).
    private static func synthesizeKyiziBellWAV(amplitude: Double) -> Data {
        let sampleRate = 22_050
        let duration = 3.5
        let sampleCount = Int(Double(sampleRate) * duration)
        let partials: [BellPartial] = [
            BellPartial(freq: 264.0, amp: 0.55, decay: 1.15),
            BellPartial(freq: 528.0, amp: 0.28, decay: 1.65),
            BellPartial(freq: 795.0, amp: 0.14, decay: 2.35),
            BellPartial(freq: 1_056.0, amp: 0.08, decay: 3.10),
        ]

        var pcm = Data(capacity: sampleCount * 2)
        for idx in 0..<sampleCount {
            let time = Double(idx) / Double(sampleRate)
            let attack = min(1.0, time / 0.012)
            var sample = 0.0
            for part in partials {
                sample += part.amp * exp(-part.decay * time) * sin(2.0 * Double.pi * part.freq * time)
            }
            let scaled = max(-1.0, min(1.0, sample * attack * amplitude))
            var int16Sample = Int16(scaled * Double(Int16.max)).littleEndian
            withUnsafeBytes(of: &int16Sample) { pcm.append(contentsOf: $0) }
        }

        let dataSize = UInt32(pcm.count)
        var header = Data(capacity: 44)
        header.append(contentsOf: "RIFF".utf8)
        appendLE(UInt32(36) + dataSize, to: &header)
        header.append(contentsOf: "WAVEfmt ".utf8)
        appendLE(UInt32(16), to: &header)
        appendLE(UInt16(1), to: &header)
        appendLE(UInt16(1), to: &header)
        appendLE(UInt32(sampleRate), to: &header)
        appendLE(UInt32(sampleRate * 2), to: &header)
        appendLE(UInt16(2), to: &header)
        appendLE(UInt16(16), to: &header)
        header.append(contentsOf: "data".utf8)
        appendLE(dataSize, to: &header)
        header.append(pcm)
        return header
    }

    private static func appendLE<T: FixedWidthInteger>(_ value: T, to data: inout Data) {
        var little = value.littleEndian
        withUnsafeBytes(of: &little) { data.append(contentsOf: $0) }
    }
}
