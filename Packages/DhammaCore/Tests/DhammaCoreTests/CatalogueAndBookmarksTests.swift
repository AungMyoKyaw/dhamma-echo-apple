import Foundation
import GRDB
import Testing
@testable import DhammaCore

@Suite("CatalogueAndBookmarks")
struct CatalogueAndBookmarksTests {
    private static func bundledDBURL() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Resources/dhamma.db")
    }

    @Test("Bundled dhamma.db uses idx_media_collections_collection_track and excludes file:/// rows when playableOnly=true")
    func indexAndPlayableFiltering() async throws {
        let dbURL = Self.bundledDBURL()
        guard FileManager.default.fileExists(atPath: dbURL.path) else { return }

        let store = try CatalogueStore(databaseURL: dbURL)
        let summary = try await store.summary()
        #expect(summary.playableAudioCount == 29_070)
        #expect(summary.playableEbookCount == 2_486)
        #expect(summary.playableVideoCount < summary.videoCount)

        // Verify FTS5 query finds results quickly.
        let ftsResults = try await store.searchMedia(SearchQuery(text: "Abhidhamma", playableOnly: true, limit: 15))
        #expect(!ftsResults.items.isEmpty)
        let allValid = ftsResults.items.allSatisfy { $0.validatedHTTPSURL != nil }
        #expect(allValid)

        // Verify EXPLAIN QUERY PLAN uses the collection_id index.
        let dbQueue = try DatabaseQueue(path: dbURL.path)
        let plan = try await dbQueue.read { db in
            try Row.fetchAll(
                db,
                sql: "EXPLAIN QUERY PLAN SELECT media_id FROM media_collections WHERE collection_id = 1 ORDER BY track_number ASC"
            ).map { ($0["detail"] as String?) ?? "" }
        }
        #expect(plan.contains { $0.contains("idx_media_collections_collection_track") })
    }

    @Test("Study bookmarks and PDF pageIndex resume persist and enqueue CloudKit sync changes")
    func bookmarksAndPDFPageResume() async throws {
        let store = try UserStateStore(inMemory: true)
        let bookmark = StudyBookmark(id: "bm-1", talkId: 7279, position: 0, pageIndex: 14, note: "Anicca note", createdAt: 3_000)
        try await store.saveBookmark(bookmark)
        try await store.saveResume(ResumeEntry(talkId: 7279, position: 0, duration: 0, pageIndex: 14, updatedAt: 3_000))

        let snap = try await store.snapshot()
        #expect(snap.bookmarks.count == 1)
        #expect(snap.bookmarks.first?.pageIndex == 14)
        #expect(snap.resumes[7279]?.pageIndex == 14)

        let pending = try await store.pendingSyncChanges()
        #expect(pending.contains { $0.recordKind == .bookmark && $0.recordKey == "bm-1" })

        try await store.deleteBookmark(id: "bm-1")
        #expect((try await store.bookmarks(forTalkId: 7279)).isEmpty)
    }

    @Test("FTS5 query builder escapes quotes and produces prefix AND clauses")
    func fts5QueryEscaping() {
        #expect(CatalogueStore.makeFTS5Query(from: "mogok \"vipassana\"") == "\"mogok\"* AND \"vipassana\"*")
        #expect(CatalogueStore.makeFTS5Query(from: "   ") == nil)
    }
}
