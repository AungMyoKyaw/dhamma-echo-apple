import Foundation
import Observation

public enum DownloadError: Error, LocalizedError, Sendable {
    case notDownloadable
    case unapprovedURL
    case httpStatus(Int)
    case emptyFile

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
        }
    }
}

/// Host-allowlisted HTTPS downloader for offline MP3 talks and PDF eBooks.
/// Uses atomic `.part` staging and automatic `www.dhammadownload.com` / apex retry.
@MainActor
@Observable
public final class DownloadManager {
    public private(set) var activeProgress: [Int64: Double] = [:]
    public private(set) var lastErrors: [Int64: String] = [:]

    private let store: UserStateStore
    private let downloadsDir: URL
    private let session: URLSession
    private var activeTasks: [Int64: Task<Void, Never>] = [:]
    private var onDownloadsChanged: (@MainActor () async -> Void)?

    public init(
        store: UserStateStore,
        downloadsDirectory: URL = AppStoragePaths.downloadsDirectory(),
        session: URLSession = .shared,
        onDownloadsChanged: (@MainActor () async -> Void)? = nil
    ) {
        self.store = store
        self.downloadsDir = downloadsDirectory
        self.session = session
        self.onDownloadsChanged = onDownloadsChanged
        try? FileManager.default.createDirectory(at: downloadsDirectory, withIntermediateDirectories: true)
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
        activeProgress[talkId] != nil
    }

    public func startDownload(for talk: Talk) {
        guard activeTasks[talk.id] == nil else { return }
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

        let task = Task { [weak self] in
            guard let self else { return }
            defer {
                self.activeTasks[talk.id] = nil
                self.activeProgress[talk.id] = nil
            }

            var lastError: Error = DownloadError.unapprovedURL
            for candidate in candidates {
                if Task.isCancelled { return }
                do {
                    let byteCount = try await self.downloadFile(
                        from: candidate,
                        toPartURL: partURL,
                        finalURL: targetURL,
                        talkId: talk.id
                    )
                    let record = DownloadRecord(
                        talkId: talk.id,
                        fileName: targetFileName,
                        fileSize: byteCount,
                        createdAt: Int64(Date().timeIntervalSince1970)
                    )
                    try await self.store.saveDownload(record)
                    await self.onDownloadsChanged?()
                    return
                } catch is CancellationError {
                    try? FileManager.default.removeItem(at: partURL)
                    return
                } catch {
                    try? FileManager.default.removeItem(at: partURL)
                    lastError = error
                }
            }
            self.lastErrors[talk.id] = lastError.localizedDescription
        }
        activeTasks[talk.id] = task
    }

    public func cancelDownload(talkId: Int64) {
        activeTasks[talkId]?.cancel()
        activeTasks[talkId] = nil
        activeProgress[talkId] = nil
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

    private func downloadFile(
        from remoteURL: URL,
        toPartURL partURL: URL,
        finalURL: URL,
        talkId: Int64
    ) async throws -> Int64 {
        let (bytes, response) = try await session.bytes(from: remoteURL)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw DownloadError.httpStatus(http.statusCode)
        }

        let expectedLength = response.expectedContentLength
        let fm = FileManager.default
        if fm.fileExists(atPath: partURL.path) {
            try fm.removeItem(at: partURL)
        }
        fm.createFile(atPath: partURL.path, contents: nil)
        let handle = try FileHandle(forWritingTo: partURL)
        defer { try? handle.close() }

        var buffer = Data()
        buffer.reserveCapacity(65_536)
        var written: Int64 = 0
        var lastReported: Double = 0

        for try await byte in bytes {
            if Task.isCancelled { throw CancellationError() }
            buffer.append(byte)
            if buffer.count >= 65_536 {
                try handle.write(contentsOf: buffer)
                written += Int64(buffer.count)
                buffer.removeAll(keepingCapacity: true)
                if expectedLength > 0 {
                    let progress = min(0.99, Double(written) / Double(expectedLength))
                    if progress - lastReported >= 0.02 {
                        lastReported = progress
                        activeProgress[talkId] = progress
                    }
                }
            }
        }

        if !buffer.isEmpty {
            try handle.write(contentsOf: buffer)
            written += Int64(buffer.count)
        }
        try handle.close()

        guard written > 0 else {
            throw DownloadError.emptyFile
        }

        if fm.fileExists(atPath: finalURL.path) {
            try fm.removeItem(at: finalURL)
        }
        try fm.moveItem(at: partURL, to: finalURL)
        activeProgress[talkId] = 1.0
        return written
    }
}
