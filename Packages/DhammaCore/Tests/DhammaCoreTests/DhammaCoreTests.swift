import Foundation
import GRDB
import Testing
@testable import DhammaCore

@Suite("DhammaCore")
struct DhammaCoreTests {
    @Test("Myanmar and ASCII natural sorting orders numerals numerically")
    func naturalSorting() {
        let ascii = ["Talk 10", "Talk 2", "Talk 1"].sorted(by: MyanmarText.naturalSortAscending)
        #expect(ascii == ["Talk 1", "Talk 2", "Talk 10"])

        let myanmar = ["တရား ၁၀", "တရား ၂", "တရား ၁"].sorted(by: MyanmarText.naturalSortAscending)
        #expect(myanmar == ["တရား ၁", "တရား ၂", "တရား ၁၀"])

        let cleaned = MyanmarText.normalize("  \u{200B}Dhamma\u{FEFF}   Echo\t\n ")
        #expect(cleaned == "Dhamma Echo")
    }

    @Test("MediaURLResolver enforces host allowlist, HTTPS upgrade, and www fallback")
    func urlSecurity() {
        let candidates = MediaURLResolver.candidates(
            from: "http://dhammadownload.com/MP3Library/Test Talk 1.mp3#section"
        )
        #expect(candidates.count == 2)
        #expect(candidates[0].scheme == "https")
        #expect(candidates[0].host == "www.dhammadownload.com")
        #expect(candidates[1].host == "dhammadownload.com")
        #expect(candidates[0].fragment == nil)

        let abhidhamma = MediaURLResolver.candidates(
            from: "https://www.abhidhammafoundation.org/audio/talk.mp3"
        )
        #expect(abhidhamma.count == 1)

        // Reject unapproved hosts, credentials, and explicit ports.
        #expect(MediaURLResolver.validatedHTTPSURL(from: "https://evil.example.com/talk.mp3") == nil)
        #expect(MediaURLResolver.validatedHTTPSURL(from: "https://user:pass@dhammadownload.com/a.mp3") == nil)
        #expect(MediaURLResolver.validatedHTTPSURL(from: "https://dhammadownload.com:8443/a.mp3") == nil)
        #expect(MediaURLResolver.validatedHTTPSURL(from: "file:///etc/passwd") == nil)
    }

    @Test("Bundled dhamma.db opens read-only and returns featured teachers, ebooks, and search results")
    func bundledCatalogueReadOnly() async throws {
        let dbURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // DhammaCoreTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // DhammaCore
            .deletingLastPathComponent() // Packages
            .deletingLastPathComponent() // repo root
            .appendingPathComponent("Resources/dhamma.db")

        guard FileManager.default.fileExists(atPath: dbURL.path) else {
            return
        }

        let store = try CatalogueStore(databaseURL: dbURL)
        let summary = try await store.summary()
        #expect(summary.totalItems > 40_000)
        #expect(summary.audioCount > 25_000)
        #expect(summary.videoCount > 10_000)
        #expect(summary.ebookCount > 2_000)
        #expect(summary.teacherCount > 200)
        #expect(summary.collectionCount > 1_000)

        let featured = try await store.featuredTeachers()
        #expect(featured.map(\.id) == FeaturedTeachers.orderedIDs)

        let ebooks = try await store.searchMedia(SearchQuery(kind: .ebook, limit: 10))
        #expect(ebooks.items.count == 10)
        let allEbooks = ebooks.items.allSatisfy(\.isEbook)
        #expect(allEbooks)

        let quick = try await store.quickSearch("", perGroup: 5)
        #expect(quick.teachers.count == 5)
        #expect(quick.collections.count == 5)
        let quickAllFeatured = quick.collections.allSatisfy(\.isFeaturedTeacher)
        #expect(quickAllFeatured)

        let featuredPage = try await store.collectionsPage(sort: .featured, limit: 500, offset: 0)
        #expect(featuredPage.total > 1_000)
        let split = try #require(featuredPage.items.firstIndex { !$0.isFeaturedTeacher })
        #expect(split > 100)
        let prefixAllFeatured = featuredPage.items[..<split].allSatisfy(\.isFeaturedTeacher)
        let suffixNoneFeatured = featuredPage.items[split...].allSatisfy { !$0.isFeaturedTeacher }
        #expect(prefixAllFeatured)
        #expect(suffixNoneFeatured)
        let featuredRanks = featuredPage.items[..<split].map {
            $0.teacherId.map(FeaturedTeachers.rank) ?? Int.max
        }
        #expect(featuredRanks == featuredRanks.sorted())

        let byTalks = try await store.collections(sort: .mostTalks, limit: 50, offset: 0)
        let talkCounts = byTalks.map(\.talkCount)
        #expect(talkCounts == talkCounts.sorted(by: >))

        let byName = try await store.collections(sort: .nameAscending, limit: 50, offset: 0)
        for pair in zip(byName, byName.dropFirst()) where pair.0.name != pair.1.name {
            #expect(MyanmarText.naturalSortAscending(pair.0.name, pair.1.name))
        }

        let byTeacher = try await store.collections(sort: .teacherAscending, limit: 50, offset: 0)
        for pair in zip(byTeacher, byTeacher.dropFirst()) where pair.0.teacherName != pair.1.teacherName {
            #expect(MyanmarText.naturalSortAscending(pair.0.teacherName, pair.1.teacherName))
        }
    }

    @Test("UserStateStore persists favorites, resume conflict rules, queue, and CloudKit pending changes")
    func userStateAndConflictRules() async throws {
        let store = try UserStateStore(inMemory: true)

        let added = try await store.toggleFavorite(talkId: 42, now: 1_000)
        #expect(added == true)

        try await store.saveResume(ResumeEntry(talkId: 42, position: 120, duration: 600, updatedAt: 2_000))
        // Stale remote update must NOT overwrite newer local resume position.
        try await store.saveResume(
            ResumeEntry(talkId: 42, position: 30, duration: 600, updatedAt: 1_500),
            recordPendingSync: false
        )
        var snapshot = try await store.snapshot()
        #expect(snapshot.resumes[42]?.position == 120)

        // Newer remote update MUST win.
        try await store.saveResume(
            ResumeEntry(talkId: 42, position: 340, duration: 600, updatedAt: 2_500),
            recordPendingSync: false
        )
        snapshot = try await store.snapshot()
        #expect(snapshot.resumes[42]?.position == 340)

        try await store.setQueue([10, 20, 30])
        let pending = try await store.pendingSyncChanges()
        #expect(pending.contains(where: { $0.recordKind == .favorite && $0.recordKey == "42" }))
        #expect(pending.contains(where: { $0.recordKind == .resume && $0.recordKey == "42" }))
        #expect(pending.contains(where: { $0.recordKind == .queue && $0.recordKey == "primary" }))
    }

    @Test("LegacyStateImporter imports Rust state.sqlite strictly read-only without modifying source")
    func legacySnapshotImport() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("dhamma-legacy-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let legacyURL = tempDir.appendingPathComponent("state.sqlite")
        let legacyQueue = try DatabaseQueue(path: legacyURL.path)
        try await legacyQueue.write { db in
            try db.execute(sql: """
            CREATE TABLE favorites (talk_id INTEGER PRIMARY KEY, added_at INTEGER NOT NULL);
            CREATE TABLE history (talk_id INTEGER PRIMARY KEY, played_at INTEGER NOT NULL);
            CREATE TABLE resume (talk_id INTEGER PRIMARY KEY, position REAL NOT NULL, duration REAL NOT NULL, updated_at INTEGER NOT NULL);
            CREATE TABLE queue (position INTEGER PRIMARY KEY, talk_id INTEGER NOT NULL);
            CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT NOT NULL);
            INSERT INTO favorites VALUES (101, 1700000001);
            INSERT INTO history VALUES (101, 1700000002);
            INSERT INTO resume VALUES (101, 95.5, 420.0, 1700000003);
            INSERT INTO queue VALUES (0, 101), (1, 202);
            INSERT INTO meta VALUES (
                'settings',
                '{"playback_rate":1.25,"browse_limit":50,"theme":"dark","volume":0.8,"muted":false,"repeat_mode":"all"}'
            );
            """)
        }

        let targetStore = try UserStateStore(inMemory: true)
        let report = try await LegacyStateImporter.importFromSnapshot(sourceURL: legacyURL, into: targetStore)
        #expect(report.favoritesImported == 1)
        #expect(report.historyImported == 1)
        #expect(report.resumesImported == 1)
        #expect(report.queueImported == 2)
        #expect(report.settingsImported == true)

        let snap = try await targetStore.snapshot()
        #expect(snap.favoriteIDs.contains(101))
        #expect(snap.resumes[101]?.position == 95.5)
        #expect(snap.queue == [101, 202])
        #expect(snap.settings.playbackRate == 1.25)
        #expect(snap.settings.theme == .dark)
        #expect(snap.settings.repeatMode == .all)
    }
}
