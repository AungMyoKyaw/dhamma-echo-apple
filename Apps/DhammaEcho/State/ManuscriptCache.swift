import Foundation

/// Bounded disk cache (`Caches/Manuscripts/`) for streamed remote PDF manuscripts
/// with determinate byte progress reporting and `%PDF` magic-byte validation.
actor ManuscriptCache {
    static let shared = ManuscriptCache()
    private static let maxCacheBytes: Int64 = 500 * 1_048_576
    private static let pdfMagic = Data("%PDF".utf8)

    private var cacheDirectory: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = base.appendingPathComponent("Manuscripts", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func cachedURL(for talkId: Int64) -> URL? {
        let url = cacheDirectory.appendingPathComponent("talk-\(talkId).pdf")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func fetchPDF(
        talkId: Int64,
        candidates: [URL],
        onProgress: @escaping @Sendable (Double, Int64, Int64) -> Void
    ) async throws -> URL {
        if let existing = cachedURL(for: talkId) {
            onProgress(1.0, 0, 0)
            return existing
        }

        let targetURL = cacheDirectory.appendingPathComponent("talk-\(talkId).pdf")
        var lastError: Error = NSError(
            domain: "DhammaEcho.ManuscriptCache",
            code: -1,
            userInfo: [NSLocalizedDescriptionKey: "No approved HTTPS PDF URL available."]
        )

        for candidate in candidates {
            do {
                let (bytes, response) = try await URLSession.shared.bytes(from: candidate)
                if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                    lastError = NSError(
                        domain: "DhammaEcho.ManuscriptCache",
                        code: http.statusCode,
                        userInfo: [NSLocalizedDescriptionKey: "Server returned HTTP \(http.statusCode)."]
                    )
                    continue
                }

                let expected = response.expectedContentLength > 0 ? response.expectedContentLength : 0
                let partURL = cacheDirectory.appendingPathComponent("talk-\(talkId).pdf.part")
                let fm = FileManager.default
                if fm.fileExists(atPath: partURL.path) {
                    try? fm.removeItem(at: partURL)
                }
                fm.createFile(atPath: partURL.path, contents: nil)
                let handle = try FileHandle(forWritingTo: partURL)
                defer { try? handle.close() }

                var buffer = Data()
                buffer.reserveCapacity(65_536)
                var header = Data()
                var received: Int64 = 0
                var lastReported: Double = -0.05

                for try await byte in bytes {
                    if header.count < 4 {
                        header.append(byte)
                    }
                    buffer.append(byte)
                    received += 1
                    if buffer.count >= 32_768 {
                        try handle.write(contentsOf: buffer)
                        buffer.removeAll(keepingCapacity: true)
                        let fraction = expected > 0 ? min(Double(received) / Double(expected), 0.99) : 0
                        if fraction - lastReported >= 0.02 || expected == 0 {
                            lastReported = fraction
                            onProgress(fraction, received, expected)
                        }
                    }
                }
                if !buffer.isEmpty {
                    try handle.write(contentsOf: buffer)
                }

                guard header == Self.pdfMagic else {
                    try? fm.removeItem(at: partURL)
                    lastError = NSError(
                        domain: "DhammaEcho.ManuscriptCache",
                        code: -2,
                        userInfo: [NSLocalizedDescriptionKey: "Downloaded file is not a valid PDF document."]
                    )
                    continue
                }

                if fm.fileExists(atPath: targetURL.path) {
                    try? fm.removeItem(at: targetURL)
                }
                try fm.moveItem(at: partURL, to: targetURL)
                evictIfNeeded()
                onProgress(1.0, received, max(expected, received))
                return targetURL
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    private struct CachedPDFEntry {
        let url: URL
        let size: Int64
        let date: Date
    }

    private func evictIfNeeded() {
        let fm = FileManager.default
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey]
        guard let items = try? fm.contentsOfDirectory(at: cacheDirectory, includingPropertiesForKeys: Array(keys)) else {
            return
        }
        var entries: [CachedPDFEntry] = []
        var total: Int64 = 0
        for item in items where item.pathExtension == "pdf" {
            let vals = try? item.resourceValues(forKeys: keys)
            let size = Int64(vals?.fileSize ?? 0)
            let date = vals?.contentModificationDate ?? .distantPast
            entries.append(CachedPDFEntry(url: item, size: size, date: date))
            total += size
        }
        guard total > Self.maxCacheBytes else { return }
        entries.sort { $0.date < $1.date }
        for entry in entries {
            try? fm.removeItem(at: entry.url)
            total -= entry.size
            if total <= Self.maxCacheBytes * 3 / 4 { break }
        }
    }
}
