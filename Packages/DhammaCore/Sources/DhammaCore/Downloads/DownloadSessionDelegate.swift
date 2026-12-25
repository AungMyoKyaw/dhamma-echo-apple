import Foundation

struct DownloadTaskSpec: Sendable {
    let talkId: Int64
    let partURL: URL
    let finalURL: URL
    let targetFileName: String
    let candidates: [URL]
    let candidateIndex: Int
}

struct DownloadCompletionResult: Sendable {
    let talkId: Int64
    let spec: DownloadTaskSpec
    let outcome: Result<Int64, DownloadError>
}

/// Nonisolated `URLSessionDownloadDelegate` that moves temp files synchronously inside
/// `didFinishDownloadingTo`, validates HTTP 2xx + non-empty bytes, and throttles progress callbacks.
final class DownloadSessionDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var specsByTaskID: [Int: DownloadTaskSpec] = [:]
    private var lastReportedProgress: [Int: (progress: Double, time: TimeInterval)] = [:]

    var onProgress: (@Sendable (Int64, Double) -> Void)?
    var onCompletion: (@Sendable (DownloadCompletionResult) -> Void)?
    var onBackgroundEventsFinished: (@Sendable () -> Void)?

    func register(_ spec: DownloadTaskSpec, for taskIdentifier: Int) {
        lock.lock()
        defer { lock.unlock() }
        specsByTaskID[taskIdentifier] = spec
        lastReportedProgress[taskIdentifier] = (0, 0)
    }

    func unregister(taskIdentifier: Int) {
        lock.lock()
        defer { lock.unlock() }
        specsByTaskID[taskIdentifier] = nil
        lastReportedProgress[taskIdentifier] = nil
    }

    private func spec(for taskIdentifier: Int) -> DownloadTaskSpec? {
        lock.lock()
        defer { lock.unlock() }
        return specsByTaskID[taskIdentifier]
    }

    private func popSpec(for taskIdentifier: Int) -> DownloadTaskSpec? {
        lock.lock()
        defer { lock.unlock() }
        lastReportedProgress[taskIdentifier] = nil
        return specsByTaskID.removeValue(forKey: taskIdentifier)
    }

    private func shouldReport(taskIdentifier: Int, progress: Double, now: TimeInterval) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        let last = lastReportedProgress[taskIdentifier] ?? (0, 0)
        if progress - last.progress >= 0.02 || now - last.time >= 0.1 || progress >= 0.99 {
            lastReportedProgress[taskIdentifier] = (progress, now)
            return true
        }
        return false
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard totalBytesExpectedToWrite > 0,
              let spec = spec(for: downloadTask.taskIdentifier) else {
            return
        }
        let progress = min(0.99, Double(totalBytesWritten) / Double(totalBytesExpectedToWrite))
        let now = Date().timeIntervalSinceReferenceDate
        if shouldReport(taskIdentifier: downloadTask.taskIdentifier, progress: progress, now: now) {
            onProgress?(spec.talkId, progress)
        }
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        guard let spec = popSpec(for: downloadTask.taskIdentifier) else { return }

        if let http = downloadTask.response as? HTTPURLResponse,
           !(200...299).contains(http.statusCode) {
            onCompletion?(DownloadCompletionResult(
                talkId: spec.talkId,
                spec: spec,
                outcome: .failure(.httpStatus(http.statusCode))
            ))
            return
        }

        let fm = FileManager.default
        do {
            let parent = spec.finalURL.deletingLastPathComponent()
            try fm.createDirectory(at: parent, withIntermediateDirectories: true)
            if fm.fileExists(atPath: spec.partURL.path) {
                try fm.removeItem(at: spec.partURL)
            }
            try fm.moveItem(at: location, to: spec.partURL)

            let attrs = try fm.attributesOfItem(atPath: spec.partURL.path)
            let byteCount = (attrs[.size] as? NSNumber)?.int64Value ?? 0
            guard byteCount > 0 else {
                try? fm.removeItem(at: spec.partURL)
                onCompletion?(DownloadCompletionResult(
                    talkId: spec.talkId,
                    spec: spec,
                    outcome: .failure(.emptyFile)
                ))
                return
            }

            if fm.fileExists(atPath: spec.finalURL.path) {
                try fm.removeItem(at: spec.finalURL)
            }
            try fm.moveItem(at: spec.partURL, to: spec.finalURL)
            onCompletion?(DownloadCompletionResult(
                talkId: spec.talkId,
                spec: spec,
                outcome: .success(byteCount)
            ))
        } catch {
            try? fm.removeItem(at: spec.partURL)
            onCompletion?(DownloadCompletionResult(
                talkId: spec.talkId,
                spec: spec,
                outcome: .failure(.transport(error.localizedDescription))
            ))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        guard let spec = popSpec(for: task.taskIdentifier) else { return }
        if let error {
            let nsError = error as NSError
            try? FileManager.default.removeItem(at: spec.partURL)
            if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled {
                onCompletion?(DownloadCompletionResult(talkId: spec.talkId, spec: spec, outcome: .failure(.cancelled)))
            } else {
                onCompletion?(DownloadCompletionResult(
                    talkId: spec.talkId,
                    spec: spec,
                    outcome: .failure(.transport(error.localizedDescription))
                ))
            }
        }
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        onBackgroundEventsFinished?()
    }
}
