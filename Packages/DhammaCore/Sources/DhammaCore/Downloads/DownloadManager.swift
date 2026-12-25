import Foundation
import Observation

public enum DownloadError: Error, LocalizedError, Sendable {
    case notDownloadable
    case unapprovedURL
    case httpStatus(Int)
    case emptyFile
    case cancelled
    case transport(String)

    public var errorDescription: String? {
        switch self {
        case .notDownloadable:
            "This format cannot be downloaded for offline use."
        case .unapprovedURL:
            "Blocked download from an unapproved remote host."
        case let .httpStatus(code):
            "Download failed with HTTP status \(code)."
        case .emptyFile:
            "Downloaded file was empty."
        case .cancelled:
            "Download cancelled."
        case let .transport(message):
            message
        }
    }
}

/// Host-allowlisted HTTPS downloader for offline MP3 talks and PDF eBooks.
/// Streams downloads off the main thread via `URLSessionDownloadDelegate` with atomic `.part` staging,
/// automatic `www.dhammadownload.com` / apex fallback, and background collection batch downloads.
@MainActor
@Observable
public final class DownloadManager {
    public static let backgroundSessionIdentifier = "com.aungmyokyaw.dhammaecho.downloads"
    public let maxConcurrentDownloads: Int

    public private(set) var activeProgress: [Int64: Double] = [:]
    public private(set) var lastErrors: [Int64: String] = [:]
    public private(set) var activeBatchTotal: Int = 0
    public private(set) var queuedTalkIDs: Set<Int64> = []
    public var backgroundCompletionHandler: (() -> Void)?

    private let store: UserStateStore
    private let downloadsDir: URL
    private let delegate = DownloadSessionDelegate()
    private let session: URLSession
    private var activeTasks: [Int64: URLSessionDownloadTask] = [:]
    private var pendingSpecs: [DownloadTaskSpec] = []
    private var onDownloadsChanged: (@MainActor () async -> Void)?

    /// Initializes the downloader. Pass a custom `URLSessionConfiguration` (e.g. with a mock `URLProtocol`)
    /// in unit tests; production uses a background `URLSessionConfiguration` on iOS/macOS when `useBackgroundSession` is true.
    public init(
        store: UserStateStore,
        downloadsDirectory: URL = AppStoragePaths.downloadsDirectory(),
        configuration: URLSessionConfiguration? = nil,
        useBackgroundSession: Bool = true,
        maxConcurrentDownloads: Int = 3,
        onDownloadsChanged: (@MainActor () async -> Void)? = nil
    ) {
        self.store = store
        self.downloadsDir = downloadsDirectory
        self.maxConcurrentDownloads = max(1, maxConcurrentDownloads)
        self.onDownloadsChanged = onDownloadsChanged
        try? FileManager.default.createDirectory(at: downloadsDirectory, withIntermediateDirectories: true)

        let sessionConfig: URLSessionConfiguration
        if let configuration {
            sessionConfig = configuration
        } else if useBackgroundSession {
            #if os(iOS) || os(macOS)
            let bgConfig = URLSessionConfiguration.background(withIdentifier: Self.backgroundSessionIdentifier)
            bgConfig.isDiscretionary = false
            bgConfig.sessionSendsLaunchEvents = true
            sessionConfig = bgConfig
            #else
            sessionConfig = URLSessionConfiguration.default
            #endif
        } else {
            sessionConfig = URLSessionConfiguration.default
        }

        self.session = URLSession(configuration: sessionConfig, delegate: delegate, delegateQueue: nil)
        wireDelegateCallbacks()
    }

    public func setDownloadsChangedHandler(_ handler: @escaping @MainActor () async -> Void) {
        self.onDownloadsChanged = handler
    }

    public func localFileURL(for record: DownloadRecord) -> URL? {
        let url = downloadsDir.appendingPathComponent(record.fileName)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    public func localFileURL(forTalkId talkId: Int64, downloads: [Int64: DownloadRecord]) -> URL? {
        guard let record = downloads[talkId] else { return nil }
        return localFileURL(for: record)
    }

    public func isDownloading(_ talkId: Int64) -> Bool {
        activeProgress[talkId] != nil || queuedTalkIDs.contains(talkId)
    }

    public func isDownloadingAny(in talks: [Talk]) -> Bool {
        talks.contains { activeProgress[$0.id] != nil || queuedTalkIDs.contains($0.id) }
    }

    public func startDownload(for talk: Talk) {
        guard activeTasks[talk.id] == nil && !queuedTalkIDs.contains(talk.id) else { return }
        guard talk.isDownloadable else {
            lastErrors[talk.id] = DownloadError.notDownloadable.localizedDescription
            return
        }
        let candidates = talk.downloadURLCandidates
        guard !candidates.isEmpty else {
            lastErrors[talk.id] = DownloadError.unapprovedURL.localizedDescription
            return
        }

        lastErrors[talk.id] = nil
        activeProgress[talk.id] = 0.01

        let ext = talk.formatLowercased
        let targetFileName = "talk-\(talk.id).\(ext)"
        let targetURL = downloadsDir.appendingPathComponent(targetFileName)
        let partURL = downloadsDir.appendingPathComponent("\(targetFileName).part")

        let spec = DownloadTaskSpec(
            talkId: talk.id,
            partURL: partURL,
            finalURL: targetURL,
            targetFileName: targetFileName,
            candidates: candidates,
            candidateIndex: 0
        )
        enqueueDownload(spec: spec)
    }

    /// Enqueues all downloadable talks in a collection that are not already downloaded or downloading.
    /// Returns the number of newly queued downloads.
    @discardableResult
    public func downloadCollection(_ talks: [Talk], existingDownloads: [Int64: DownloadRecord]) -> Int {
        var started = 0
        for talk in talks where talk.isDownloadable {
            if existingDownloads[talk.id] != nil && localFileURL(forTalkId: talk.id, downloads: existingDownloads) != nil {
                continue
            }
            if activeTasks[talk.id] != nil || queuedTalkIDs.contains(talk.id) {
                continue
            }
            startDownload(for: talk)
            if activeTasks[talk.id] != nil || queuedTalkIDs.contains(talk.id) {
                started += 1
            }
        }
        if started > 0 {
            activeBatchTotal = activeTasks.count + pendingSpecs.count
        }
        return started
    }

    public func cancelDownload(talkId: Int64) {
        if let task = activeTasks.removeValue(forKey: talkId) {
            delegate.unregister(taskIdentifier: task.taskIdentifier)
            task.cancel()
        }
        pendingSpecs.removeAll { $0.talkId == talkId }
        queuedTalkIDs.remove(talkId)
        activeProgress[talkId] = nil
        drainPendingQueue()
        if activeTasks.isEmpty && pendingSpecs.isEmpty {
            activeBatchTotal = 0
        }
    }

    public func cancelAllDownloads() {
        let tasks = activeTasks
        activeTasks.removeAll()
        pendingSpecs.removeAll()
        queuedTalkIDs.removeAll()
        for (_, task) in tasks {
            delegate.unregister(taskIdentifier: task.taskIdentifier)
            task.cancel()
        }
        activeProgress.removeAll()
        activeBatchTotal = 0
    }

    public func removeDownload(talkId: Int64, record: DownloadRecord?) async {
        cancelDownload(talkId: talkId)
        if let record {
            let fileURL = downloadsDir.appendingPathComponent(record.fileName)
            try? FileManager.default.removeItem(at: fileURL)
        }
        try? await store.deleteDownload(talkId: talkId)
        await onDownloadsChanged?()
    }

    public func removeAllDownloads(records: [Int64: DownloadRecord]) async {
        cancelAllDownloads()
        let fm = FileManager.default
        for record in records.values {
            try? fm.removeItem(at: downloadsDir.appendingPathComponent(record.fileName))
            try? await store.deleteDownload(talkId: record.talkId)
        }
        if let items = try? fm.contentsOfDirectory(at: downloadsDir, includingPropertiesForKeys: nil) {
            for item in items where item.pathExtension == "part" {
                try? fm.removeItem(at: item)
            }
        }
        await onDownloadsChanged?()
    }

    /// Removes orphaned SQLite download records whose files disappeared and sweeps stale `.part` files.
    @discardableResult
    public func reconcileStorage() async -> Int {
        let fm = FileManager.default
        let snapshot = (try? await store.snapshot()) ?? .empty
        var removedCount = 0

        for record in snapshot.downloads.values where localFileURL(for: record) == nil {
            try? await store.deleteDownload(talkId: record.talkId)
            removedCount += 1
        }

        if activeTasks.isEmpty,
           let items = try? fm.contentsOfDirectory(at: downloadsDir, includingPropertiesForKeys: nil) {
            for item in items where item.pathExtension == "part" {
                try? fm.removeItem(at: item)
                removedCount += 1
            }
        }

        if removedCount > 0 {
            await onDownloadsChanged?()
        }
        return removedCount
    }

    public func totalDownloadedBytes(records: [Int64: DownloadRecord]) -> Int64 {
        records.values.reduce(0) { partial, record in
            let url = downloadsDir.appendingPathComponent(record.fileName)
            if let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
               let size = attrs[.size] as? NSNumber {
                return partial + size.int64Value
            }
            return partial + record.fileSize
        }
    }

    public func finishBackgroundEventsIfNeeded() {
        let handler = backgroundCompletionHandler
        backgroundCompletionHandler = nil
        handler?()
    }

    private func enqueueDownload(spec: DownloadTaskSpec, bypassQueue: Bool = false) {
        guard spec.candidateIndex < spec.candidates.count else {
            activeTasks[spec.talkId] = nil
            activeProgress[spec.talkId] = nil
            queuedTalkIDs.remove(spec.talkId)
            lastErrors[spec.talkId] = DownloadError.unapprovedURL.localizedDescription
            drainPendingQueue()
            if activeTasks.isEmpty && pendingSpecs.isEmpty { activeBatchTotal = 0 }
            return
        }

        if !bypassQueue && activeTasks.count >= maxConcurrentDownloads {
            if !queuedTalkIDs.contains(spec.talkId) {
                queuedTalkIDs.insert(spec.talkId)
                pendingSpecs.append(spec)
            }
            return
        }

        queuedTalkIDs.remove(spec.talkId)
        let remoteURL = spec.candidates[spec.candidateIndex]
        let task = session.downloadTask(with: remoteURL)
        delegate.register(spec, for: task.taskIdentifier)
        activeTasks[spec.talkId] = task
        task.resume()
    }

    private func drainPendingQueue() {
        while activeTasks.count < maxConcurrentDownloads, !pendingSpecs.isEmpty {
            let next = pendingSpecs.removeFirst()
            queuedTalkIDs.remove(next.talkId)
            enqueueDownload(spec: next, bypassQueue: true)
        }
    }

    private func wireDelegateCallbacks() {
        delegate.onProgress = { [weak self] talkId, progress in
            Task { @MainActor [weak self] in
                guard let self, self.activeTasks[talkId] != nil else { return }
                self.activeProgress[talkId] = progress
            }
        }

        delegate.onCompletion = { [weak self] result in
            Task { @MainActor [weak self] in
                await self?.handleCompletion(result)
            }
        }

        delegate.onBackgroundEventsFinished = { [weak self] in
            Task { @MainActor [weak self] in
                self?.finishBackgroundEventsIfNeeded()
            }
        }
    }

    private func handleCompletion(_ result: DownloadCompletionResult) async {
        switch result.outcome {
        case let .success(byteCount):
            activeTasks[result.talkId] = nil
            activeProgress[result.talkId] = 1.0
            let record = DownloadRecord(
                talkId: result.talkId,
                fileName: result.spec.targetFileName,
                fileSize: byteCount,
                createdAt: Int64(Date().timeIntervalSince1970)
            )
            try? await store.saveDownload(record)
            activeProgress[result.talkId] = nil
            drainPendingQueue()
            if activeTasks.isEmpty && pendingSpecs.isEmpty { activeBatchTotal = 0 }
            await onDownloadsChanged?()

        case .failure(.cancelled):
            activeTasks[result.talkId] = nil
            activeProgress[result.talkId] = nil
            try? FileManager.default.removeItem(at: result.spec.partURL)
            drainPendingQueue()
            if activeTasks.isEmpty && pendingSpecs.isEmpty { activeBatchTotal = 0 }

        case let .failure(error):
            try? FileManager.default.removeItem(at: result.spec.partURL)
            let nextIndex = result.spec.candidateIndex + 1
            if nextIndex < result.spec.candidates.count {
                let nextSpec = DownloadTaskSpec(
                    talkId: result.spec.talkId,
                    partURL: result.spec.partURL,
                    finalURL: result.spec.finalURL,
                    targetFileName: result.spec.targetFileName,
                    candidates: result.spec.candidates,
                    candidateIndex: nextIndex
                )
                enqueueDownload(spec: nextSpec, bypassQueue: true)
            } else {
                activeTasks[result.talkId] = nil
                activeProgress[result.talkId] = nil
                lastErrors[result.talkId] = error.localizedDescription
                drainPendingQueue()
                if activeTasks.isEmpty && pendingSpecs.isEmpty { activeBatchTotal = 0 }
            }
        }
    }
}
