import DhammaCore
import Foundation
import Observation
#if canImport(Speech)
import Speech
#endif

/// Generates and caches offline time-synced transcripts for downloaded MP3 talks
/// using Apple's on-device `SFSpeechRecognizer` (`requiresOnDeviceRecognition = true`).
@MainActor
@Observable
public final class TranscriptManager {
    public private(set) var segmentsByTalkId: [Int64: [TranscriptSegment]] = [:]
    public private(set) var activeTalkId: Int64?
    public private(set) var statusMessage: String?

    private var transcriptsDir: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = base.appendingPathComponent("Transcripts", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    public func loadCachedTranscript(for talkId: Int64) -> [TranscriptSegment] {
        if let mem = segmentsByTalkId[talkId] {
            return mem
        }
        let url = transcriptsDir.appendingPathComponent("talk-\(talkId).json")
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([TranscriptSegment].self, from: data) else {
            return []
        }
        segmentsByTalkId[talkId] = decoded
        return decoded
    }

    public func transcribeOffline(talk: Talk, localFileURL: URL) async {
        #if canImport(Speech) && (os(iOS) || os(macOS))
        guard FileManager.default.fileExists(atPath: localFileURL.path) else {
            statusMessage = "Download this MP3 first to transcribe offline."
            return
        }
        activeTalkId = talk.id
        statusMessage = "Preparing on-device speech recognition…"
        defer { activeTalkId = nil }

        let authStatus = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status)
            }
        }
        guard authStatus == .authorized else {
            statusMessage = "Speech recognition permission is required for offline transcripts."
            return
        }

        let localeId = talk.language.lowercased().hasPrefix("my") ? "my-MM" : "en-US"
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: localeId))
                ?? SFSpeechRecognizer(locale: Locale(identifier: "en-US")),
              recognizer.isAvailable else {
            statusMessage = "On-device speech recognizer is unavailable for this language."
            return
        }

        let request = SFSpeechURLRecognitionRequest(url: localFileURL)
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = false

        do {
            let built: [TranscriptSegment] = try await withCheckedThrowingContinuation { continuation in
                recognizer.recognitionTask(with: request) { result, error in
                    if let error {
                        continuation.resume(throwing: error)
                    } else if let result, result.isFinal {
                        continuation.resume(returning: Self.chunkSegments(from: result.bestTranscription.segments))
                    }
                }
            }
            segmentsByTalkId[talk.id] = built
            if let encoded = try? JSONEncoder().encode(built) {
                try? encoded.write(to: transcriptsDir.appendingPathComponent("talk-\(talk.id).json"), options: .atomic)
            }
            statusMessage = built.isEmpty ? "No speech detected." : "Saved \(built.count) transcript lines."
        } catch {
            statusMessage = error.localizedDescription
        }
        #else
        statusMessage = "Offline transcription is not supported on this platform."
        #endif
    }

    #if canImport(Speech) && (os(iOS) || os(macOS))
    nonisolated private static func chunkSegments(from rawSegments: [SFTranscriptionSegment]) -> [TranscriptSegment] {
        var built: [TranscriptSegment] = []
        var chunkWords: [String] = []
        var chunkStart: Double = 0
        var chunkEnd: Double = 0
        for seg in rawSegments {
            if chunkWords.isEmpty { chunkStart = seg.timestamp }
            chunkWords.append(seg.substring)
            chunkEnd = seg.timestamp + seg.duration
            if chunkWords.count >= 12 {
                built.append(TranscriptSegment(
                    startTime: chunkStart,
                    endTime: chunkEnd,
                    text: chunkWords.joined(separator: " ")
                ))
                chunkWords.removeAll(keepingCapacity: true)
            }
        }
        if !chunkWords.isEmpty {
            built.append(TranscriptSegment(
                startTime: chunkStart,
                endTime: chunkEnd,
                text: chunkWords.joined(separator: " ")
            ))
        }
        return built
    }
    #endif
}
