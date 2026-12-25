import Foundation
import Testing
@testable import DhammaCore

private final class MockDownloadURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?

    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

@Suite("DownloadManager", .serialized)
struct DownloadManagerTests {
    private struct TestContext {
        let manager: DownloadManager
        let store: UserStateStore
        let dir: URL
    }

    @MainActor
    private func makeManager() throws -> TestContext {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("dhamma-dl-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let store = try UserStateStore(inMemory: true)
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockDownloadURLProtocol.self]
        let manager = DownloadManager(
            store: store,
            downloadsDirectory: dir,
            configuration: config,
            useBackgroundSession: false
        )
        return TestContext(manager: manager, store: store, dir: dir)
    }

    @Test("Fallback from www.dhammadownload.com to apex host succeeds and persists DownloadRecord")
    @MainActor
    func fallbackHostSucceeds() async throws {
        let ctx = try makeManager()
        let (manager, store, dir) = (ctx.manager, ctx.store, ctx.dir)
        defer {
            MockDownloadURLProtocol.handler = nil
            try? FileManager.default.removeItem(at: dir)
        }

        let expectedBytes = Data(repeating: 0x41, count: 1024)
        MockDownloadURLProtocol.handler = { request in
            let url = request.url!
            if url.host == "www.dhammadownload.com" {
                let resp = HTTPURLResponse(url: url, statusCode: 503, httpVersion: nil, headerFields: nil)!
                return (resp, Data())
            }
            let resp = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (resp, expectedBytes)
        }

        let talk = Talk(
            id: 901,
            title: "Fallback Test",
            format: "mp3",
            language: "my",
            url: "https://www.dhammadownload.com/MP3Library/fallback.mp3",
            teacherName: "Test",
            mediaType: "audio"
        )
        manager.startDownload(for: talk)

        for _ in 0..<40 {
            if let snap = try? await store.snapshot(), snap.downloads[901] != nil {
                break
            }
            try await Task.sleep(for: .milliseconds(50))
        }

        let snap = try await store.snapshot()
        #expect(snap.downloads[901]?.fileSize == Int64(expectedBytes.count))
        #expect(manager.lastErrors[901] == nil)
    }

    @Test("Rejects empty file response and cleans up .part file")
    @MainActor
    func emptyFileRejected() async throws {
        let ctx = try makeManager()
        let (manager, store, dir) = (ctx.manager, ctx.store, ctx.dir)
        defer {
            MockDownloadURLProtocol.handler = nil
            try? FileManager.default.removeItem(at: dir)
        }

        MockDownloadURLProtocol.handler = { request in
            let resp = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (resp, Data())
        }

        let talk = Talk(
            id: 902,
            title: "Empty File Test",
            format: "pdf",
            language: "en",
            url: "https://www.abhidhammafoundation.org/docs/empty.pdf",
            teacherName: "Test",
            mediaType: "ebook"
        )
        manager.startDownload(for: talk)

        for _ in 0..<40 {
            if manager.lastErrors[902] != nil { break }
            try await Task.sleep(for: .milliseconds(50))
        }

        let snap = try await store.snapshot()
        #expect(snap.downloads[902] == nil)
        #expect(manager.lastErrors[902] != nil)
        #expect(!FileManager.default.fileExists(atPath: dir.appendingPathComponent("talk-902.pdf.part").path))
    }

    @Test("downloadCollection skips non-downloadable and already downloaded talks")
    @MainActor
    func batchDownloadFiltersCorrectly() throws {
        let ctx = try makeManager()
        let (manager, dir) = (ctx.manager, ctx.dir)
        defer {
            manager.cancelAllDownloads()
            MockDownloadURLProtocol.handler = nil
            try? FileManager.default.removeItem(at: dir)
        }

        MockDownloadURLProtocol.handler = { request in
            let resp = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (resp, Data(repeating: 0x01, count: 64))
        }

        let mp3 = Talk(id: 1, title: "A", format: "mp3", language: "my", url: "https://dhammadownload.com/a.mp3", teacherName: "T", mediaType: "audio")
        let wma = Talk(id: 2, title: "B", format: "wma", language: "my", url: "https://dhammadownload.com/b.wma", teacherName: "T", mediaType: "audio")
        let fileTalk = Talk(id: 3, title: "C", format: "mp3", language: "my", url: "file:///X:/bad.mp3", teacherName: "T", mediaType: "audio")
        let queued = manager.downloadCollection([mp3, wma, fileTalk], existingDownloads: [:])
        #expect(queued == 1)
    }
}
